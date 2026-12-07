#!/usr/bin/env bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
parse_options deploy "$@"
discover
check_ownership false
if [[ "$ALERT_ENABLED" == true && "$ENABLE_ALERT" == false ]]; then
  fail "Existing alert is enabled. Supply --enable-alert and its verified event source/ID; refusing to disable it."
fi
start_record
if [[ "$ENABLE_ALERT" == true ]]; then
  printf '\n## Fault evidence\n\n```json\n' >> "$RECORD"
  check_events | tee -a "$RECORD"
  printf '```\n' >> "$RECORD"
fi
parameters=(
  "vmName=$VM_NAME" "workspaceName=$WORKSPACE_NAME" "location=$LOCATION"
  "computerName=$COMPUTER_NAME" "prefix=$PREFIX" "appPoolName=$APP_POOL"
  "alertEnabled=$ENABLE_ALERT" "eventSource=$EVENT_SOURCE" "eventId=$EVENT_ID"
)
template_file="$DEMO_DIR/infra/vm02-iis.bicep"
if command -v cygpath >/dev/null 2>&1; then
  template_file="$(cygpath -w "$template_file")"
fi
printf '\n## What-if\n\n```json\n' >> "$RECORD"
azure deployment group what-if --resource-group "$RESOURCE_GROUP" --name "$PREFIX" \
  --template-file "$template_file" --mode Incremental --no-pretty-print \
  --parameters "${parameters[@]}" | tee -a "$RECORD"
printf '```\n' >> "$RECORD"
if [[ "$APPLY" == false ]]; then
  printf 'Preview only. No resources deployed. Use --apply to preview and confirm deployment.\n'
  exit 0
fi
printf 'Subscription: %s\nVM: %s\nWorkspace: %s\n' "$SUBSCRIPTION_ID" "$VM_ID" "$WORKSPACE_ID"
read -r -p 'Type DEPLOY to apply only the demo monitoring additions: ' confirmation ||
  fail "No deployment confirmation received."
[[ "$confirmation" == DEPLOY ]] || fail "Deployment canceled."
check_baseline
printf '\nGuest baseline: pool Started and local HTTP 200. No guest state changed.\n' >> "$RECORD"
printf '\n## Deployment\n\n```json\n' >> "$RECORD"
azure deployment group create --resource-group "$RESOURCE_GROUP" --name "$PREFIX" \
  --template-file "$template_file" --mode Incremental \
  --parameters "${parameters[@]}" | tee -a "$RECORD"
printf '```\n' >> "$RECORD"
updated="$(list_associations)"
jq -e --argjson before "$CPU_ASSOCIATIONS" \
  '[.[] | select(.name == "cpu-perf")] == $before' <<< "$updated" >/dev/null ||
  fail "CPU DCR association changed. Inspect the shared environment before continuing."
printf '\nCPU DCR association preserved. No fault injected.\n' | tee -a "$RECORD"
printf 'Monitoring deployed. Run validate-vm02-iis.sh after event ingestion; deployment alone is not incident readiness.\n'
