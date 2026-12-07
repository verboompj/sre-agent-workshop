#!/usr/bin/env bash

set -euo pipefail
export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=no
export MSYS_NO_PATHCONV=1
DEMO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Required:
  --subscription-id <uuid> --resource-group <name>
  --vm-name <existing-vm02> --workspace-name <existing-workspace>
Optional:
  --prefix <name>       Demo resource prefix (default: sredemo-vm02-iis)
  --app-pool <name>     IIS pool (default: DefaultAppPool)
Deployment only:
  --apply              Preview, then require exact DEPLOY confirmation
  --enable-alert       Require matching recent fault evidence before enabling
Evidence options (deployment or validation):
  --event-source <name> --event-id <positive-integer>
Validation only:
  --baseline           Inspect both VMs' pool state and HTTP via Run Command
  --vm01-name <name>    Defaults to the VM02 name with trailing vm02 -> vm01
Default deployment performs what-if only. No script injects or resolves faults.
EOF
}

parse_options() {
  MODE="$1"; shift
  SUBSCRIPTION_ID=""; RESOURCE_GROUP=""; VM_NAME=""; WORKSPACE_NAME=""; VM01_NAME=""
  PREFIX="sredemo-vm02-iis"; APP_POOL="DefaultAppPool"
  APPLY=false; ENABLE_ALERT=false; BASELINE=false; EVENT_SOURCE=""; EVENT_ID=0
  while (($#)); do
    case "$1" in
      --subscription-id|--resource-group|--vm-name|--workspace-name|--prefix|--app-pool|--event-source|--event-id|--vm01-name)
        [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "Missing value for $1."
        case "$1" in
          --subscription-id) SUBSCRIPTION_ID="$2" ;;
          --resource-group) RESOURCE_GROUP="$2" ;;
          --vm-name) VM_NAME="$2" ;;
          --workspace-name) WORKSPACE_NAME="$2" ;;
          --prefix) PREFIX="$2" ;;
          --app-pool) APP_POOL="$2" ;;
          --event-source) EVENT_SOURCE="$2" ;;
          --event-id) EVENT_ID="$2" ;;
          --vm01-name)
            [[ "$MODE" == validate ]] || fail "--vm01-name is only valid for validation."
            VM01_NAME="$2" ;;
        esac
        shift 2 ;;
      --apply|--enable-alert)
        [[ "$MODE" == deploy ]] || fail "$1 is only valid for deployment."
        if [[ "$1" == --apply ]]; then APPLY=true; else ENABLE_ALERT=true; fi
        shift ;;
      --baseline)
        [[ "$MODE" == validate ]] || fail "--baseline is only valid for validation."
        BASELINE=true; shift ;;
      --help|-h) usage; exit 0 ;;
      *) fail "Unknown argument: $1." ;;
    esac
  done
  [[ "$SUBSCRIPTION_ID" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] ||
    fail "An explicit subscription UUID is required."
  for value in "$RESOURCE_GROUP" "$VM_NAME" "$WORKSPACE_NAME"; do
    [[ "$value" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,89}$ ]] || fail "Invalid or missing resource name: '$value'."
  done
  if [[ "$MODE" == validate ]]; then
    if [[ -z "$VM01_NAME" ]]; then
      [[ "$VM_NAME" == *vm02 ]] || fail "Cannot infer VM01 name; supply --vm01-name."
      VM01_NAME="${VM_NAME%vm02}vm01"
    fi
    [[ "$VM01_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,89}$ ]] || fail "Invalid VM01 name."
    [[ "${VM01_NAME,,}" != "${VM_NAME,,}" ]] || fail "VM01 and VM02 must be different targets."
  fi
  [[ "$PREFIX" =~ ^[a-z][a-z0-9-]{0,39}$ ]] || fail "Prefix must be 1-40 lowercase letters, digits, or hyphens."
  [[ "$APP_POOL" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.\ -]{0,63}$ ]] || fail "Unsupported application pool name."
  if [[ -n "$EVENT_SOURCE" || "$EVENT_ID" != 0 || "$ENABLE_ALERT" == true ]]; then
    [[ "$MODE" != discover ]] || fail "Evidence options are not valid for discovery."
    [[ "$EVENT_SOURCE" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.\ -]{0,127}$ ]] || fail "Provide a valid --event-source."
    [[ "$EVENT_ID" =~ ^[1-9][0-9]{0,4}$ && "$EVENT_ID" -le 65535 ]] || fail "Provide --event-id between 1 and 65535."
    [[ "$MODE" != deploy || "$ENABLE_ALERT" == true ]] || fail "Use --enable-alert with event evidence options."
  fi
  for tool in az jq; do command -v "$tool" >/dev/null || fail "Required tool not found: $tool."; done
}

azure() { az "$@" --subscription "$SUBSCRIPTION_ID" --only-show-errors --output json; }

list_associations() {
  local result
  result="$(azure rest --method get \
    --url "$VM_ID/providers/Microsoft.Insights/dataCollectionRuleAssociations?api-version=2022-06-01")"
  jq -e '.value | select(type == "array")' <<< "$result" ||
    fail "Invalid DCR association response."
}

discover() {
  local account vm instance statuses power_state ama workspace
  account="$(azure account show)"
  [[ "$(jq -r '.id' <<< "$account" | tr '[:upper:]' '[:lower:]')" == "${SUBSCRIPTION_ID,,}" ]] ||
    fail "Azure returned a different subscription."
  vm="$(azure vm show --resource-group "$RESOURCE_GROUP" --name "$VM_NAME")"
  VM_ID="$(jq -er '.id' <<< "$vm")"
  COMPUTER_NAME="$(jq -er '.osProfile.computerName' <<< "$vm")"
  [[ "$COMPUTER_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,14}$ ]] || fail "Invalid Windows computer name."
  [[ "$(jq -r '.storageProfile.osDisk.osType' <<< "$vm")" == Windows ]] || fail "Target must be a Windows VM."
  instance="$(azure vm get-instance-view --resource-group "$RESOURCE_GROUP" --name "$VM_NAME")"
  statuses="$(jq -e '.instanceView.statuses // .statuses | select(type == "array")' <<< "$instance")" ||
    fail "Unable to determine VM power state: instance-view statuses are missing or invalid."
  power_state="$(jq -er '[.[] | .code | select(type == "string") | select(startswith("PowerState/"))] |
    if length == 1 then .[0] else empty end' <<< "$statuses")" ||
    fail "Unable to determine VM power state: expected exactly one PowerState status."
  [[ "$power_state" == PowerState/running ]] ||
    fail "Target VM is not running ($power_state); start it explicitly before deployment."
  ama="$(azure vm extension show --resource-group "$RESOURCE_GROUP" --vm-name "$VM_NAME" --name AzureMonitorWindowsAgent)"
  jq -e '.provisioningState == "Succeeded"' <<< "$ama" >/dev/null || fail "Azure Monitor Agent is not healthy."
  workspace="$(azure monitor log-analytics workspace show --resource-group "$RESOURCE_GROUP" --workspace-name "$WORKSPACE_NAME")"
  WORKSPACE_ID="$(jq -er '.id' <<< "$workspace")"
  WORKSPACE_GUID="$(jq -er '.customerId' <<< "$workspace")"
  LOCATION="$(jq -er '.location' <<< "$workspace")"
  ASSOCIATIONS="$(list_associations)"
  CPU_ASSOCIATIONS="$(jq '[.[] | select(.name == "cpu-perf")]' <<< "$ASSOCIATIONS")"
  jq -e 'length == 1 and (.[0].properties.dataCollectionRuleId | type == "string" and length > 0)' \
    <<< "$CPU_ASSOCIATIONS" >/dev/null || fail "Expected existing cpu-perf association is missing."
  DCR_NAME="${PREFIX}-events"; ALERT_NAME="${PREFIX}-alert"; ASSOCIATION_NAME="${PREFIX}-events"
  local scope="${WORKSPACE_ID%/providers/*}"
  DCR_ID="$scope/providers/Microsoft.Insights/dataCollectionRules/$DCR_NAME"
  ALERT_ID="$scope/providers/Microsoft.Insights/scheduledQueryRules/$ALERT_NAME"
  OWNER_DESCRIPTION="$PREFIX: VM02 IIS event collection"
  DISCOVERY="$(jq -n --arg subscriptionId "$SUBSCRIPTION_ID" --arg vmId "$VM_ID" \
    --arg computerName "$COMPUTER_NAME" --arg workspaceId "$WORKSPACE_ID" \
    --arg workspaceGuid "$WORKSPACE_GUID" --arg location "$LOCATION" --arg prefix "$PREFIX" \
    --arg appPool "$APP_POOL" --argjson associations "$ASSOCIATIONS" \
    '{subscriptionId:$subscriptionId,vmId:$vmId,computerName:$computerName,
      workspaceId:$workspaceId,workspaceGuid:$workspaceGuid,location:$location,
      prefix:$prefix,appPool:$appPool,associations:$associations}')"
}

check_ownership() {
  local require_existing="$1" resources id existing item association
  resources="$(azure resource list --resource-group "$RESOURCE_GROUP")"
  ALERT_ENABLED=false
  for id in "$DCR_ID" "$ALERT_ID"; do
    existing="$(jq --arg id "$id" '[.[] | select((.id | ascii_downcase) == ($id | ascii_downcase))] | length' <<< "$resources")"
    if [[ "$existing" == 0 ]]; then
      [[ "$require_existing" == false ]] || fail "Demo resource is missing: $id."
      continue
    fi
    item="$(azure resource show --ids "$id")"
    jq -e --arg owner "$PREFIX" --arg vm "$VM_ID" --arg workspace "$WORKSPACE_ID" --arg pool "$APP_POOL" \
      '.tags.demo == $owner and .tags.targetVm == $vm and .tags.targetWorkspace == $workspace and .tags.appPool == $pool' \
      <<< "$item" >/dev/null || fail "Resource ownership or target collision: $id."
    if [[ "$id" == "$DCR_ID" ]]; then
      jq -e --arg workspace "$WORKSPACE_ID" \
        '.properties.destinations.logAnalytics | length == 1 and .[0].workspaceResourceId == $workspace' \
        <<< "$item" >/dev/null || fail "Existing event DCR points to another workspace."
    else
      jq -e --arg workspace "$WORKSPACE_ID" '.properties.scopes == [$workspace]' \
        <<< "$item" >/dev/null || fail "Existing alert has a different scope."
      ALERT_ENABLED="$(jq -er '.properties.enabled | tostring' <<< "$item")"
    fi
  done
  association="$(jq --arg name "$ASSOCIATION_NAME" '[.[] | select(.name == $name)]' <<< "$ASSOCIATIONS")"
  if [[ "$(jq 'length' <<< "$association")" == 0 ]]; then
    [[ "$require_existing" == false ]] || fail "Demo DCR association is missing."
  else
    jq -e --arg dcr "$DCR_ID" --arg owner "$OWNER_DESCRIPTION" \
      'length == 1 and .[0].properties.dataCollectionRuleId == $dcr and .[0].properties.description == $owner' \
      <<< "$association" >/dev/null || fail "Demo association ownership or target collision."
  fi
}

event_filter() {
  printf "Event\n| where Computer =~ '%s' and _ResourceId =~ '%s'\n" "$COMPUTER_NAME" "$VM_ID"
  if [[ -n "$EVENT_SOURCE" ]]; then
    printf "| where Source =~ '%s' and EventID == %s\n" "$EVENT_SOURCE" "$EVENT_ID"
    printf "| where RenderedDescription contains '%s'\n" "$APP_POOL"
    printf '| where RenderedDescription has "stopped" or RenderedDescription has "terminated"\n'
  fi
}

check_events() {
  local query result
  query="$(event_filter)"$'\n''| where TimeGenerated > ago(30m)'$'\n''| summarize Count=count()'
  result="$(azure monitor log-analytics query --workspace "$WORKSPACE_GUID" --analytics-query "$query")"
  jq -e 'type == "array" and length > 0 and (.[0].Count | tonumber) > 0' <<< "$result" >/dev/null ||
    fail "No matching VM02 events in the last 30 minutes. Check ingestion and the chosen fault signature."
  printf '%s\n' "$result"
}

check_baseline() {
  local script result target_vm="${1:-$VM_NAME}" target_pool="${2:-$APP_POOL}"
  script="\$ErrorActionPreference = 'Stop'
Import-Module WebAdministration
if ((Get-WebAppPoolState -Name '$target_pool').Value -ne 'Started') { throw 'Target pool is not started.' }
\$response = Invoke-WebRequest -Uri 'http://localhost/' -UseBasicParsing -TimeoutSec 15
if (\$response.StatusCode -ne 200) { throw 'Local IIS baseline is not HTTP 200.' }
Write-Output 'SRE_DEMO_BASELINE_OK'"
  result="$(azure vm run-command invoke --resource-group "$RESOURCE_GROUP" --name "$target_vm" \
    --command-id RunPowerShellScript --scripts "$script")"
  printf '\n## Guest baseline output: %s\n\n```json\n%s\n```\n' "$target_vm" "$result" >> "$RECORD"
  if ! jq -e '
    (.value | type == "array") and
    any(.value[];
      .code == "ComponentStatus/StdOut/succeeded" and
      (.message | type == "string") and
      (.message | split("\n") | any(.[]; rtrimstr("\r") == "SRE_DEMO_BASELINE_OK"))) and
    all(.value[];
      .level != "Error" and
      ((.code // "") | endswith("/failed") | not) and
      (if .code == "ComponentStatus/StdErr/succeeded" then
        ((.message // "") | test("\\S") | not)
       else true end))
  ' <<< "$result" >/dev/null; then
    printf 'Guest Run Command output (%s):\n%s\n' "$target_vm" "$result" >&2
    fail "Guest baseline inspection failed. Pool and HTTP state were not changed."
  fi
}

start_record() {
  mkdir -p "$DEMO_DIR/output"
  RECORD="$(mktemp "$DEMO_DIR/output/vm02-iis-XXXXXXXX.md")"
  printf '# VM02 IIS %s\n\nTimestamp: %s\n\n## Target\n\n```json\n%s\n```\n' \
    "$MODE" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$DISCOVERY" > "$RECORD"
  printf 'Execution record: %s\n' "$RECORD" >&2
  trap 'status=$?; printf "\nExit status: %s\n" "$status" >> "$RECORD"' EXIT
}
