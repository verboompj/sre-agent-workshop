#!/usr/bin/env bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
parse_options validate "$@"
discover
start_record
printf '========================================\n  VM01 + VM02 Demo - Validation\n========================================\n'
vm01_discovery="$(set -e; VM_NAME="$VM01_NAME"; discover; printf '%s\n' "$DISCOVERY")"
printf '\n## VM01 target\n\n```json\n%s\n```\n' "$vm01_discovery" >> "$RECORD"
printf '[PASS] VM01 running, Monitor Agent healthy, CPU collection present\n' | tee -a "$RECORD"
if [[ "$BASELINE" == true ]]; then
  check_baseline "$VM01_NAME" DefaultAppPool
  printf '[PASS] VM01 IIS pool Started, HTTP 200\n' | tee -a "$RECORD"
fi
vm01_id="$(jq -er '.vmId' <<< "$vm01_discovery")"
vm01_computer="$(jq -er '.computerName' <<< "$vm01_discovery")"
cpu_query="Perf
| where TimeGenerated > ago(5m)
| where Computer =~ '$vm01_computer' and _ResourceId =~ '$vm01_id'
| where ObjectName == 'Processor' and CounterName == '% Processor Time' and InstanceName == '_Total'
| summarize Samples=count(), AvgCpu=avg(CounterValue)"
cpu_result="$(azure monitor log-analytics query --workspace "$WORKSPACE_GUID" --analytics-query "$cpu_query")"
printf '\n## VM01 CPU telemetry\n\n```json\n%s\n```\n' "$cpu_result" >> "$RECORD"
jq -e 'type == "array" and length > 0 and (.[0].Samples | tonumber) > 0 and
  (.[0].AvgCpu | type == "number") and .[0].AvgCpu < 85' <<< "$cpu_result" >/dev/null ||
  fail "VM01 CPU baseline failed: require fresh samples with five-minute average below 85%."
printf '[PASS] VM01 fresh CPU telemetry below 85%%\n' | tee -a "$RECORD"
printf '%s\n' '--- VM02 ---' | tee -a "$RECORD"
printf '[PASS] VM running, Monitor Agent healthy, CPU collection present\n' | tee -a "$RECORD"
if [[ "$BASELINE" == true ]]; then
  check_baseline
  printf '[PASS] IIS pool Started, HTTP 200\n' | tee -a "$RECORD"
else
  printf '[SKIP] IIS baseline; use --baseline to check pool and HTTP\n' | tee -a "$RECORD"
fi
check_ownership true
printf '[PASS] Demo monitoring ownership and targets\n' | tee -a "$RECORD"
printf '\n## Event evidence\n\n```json\n' >> "$RECORD"
check_events >> "$RECORD"
printf '```\n' >> "$RECORD"
printf '[PASS] Fresh VM02 events\n' | tee -a "$RECORD"
if [[ "$ALERT_ENABLED" == false ]]; then
  printf '[PENDING] IIS alert remains disabled; fault detection not verified\n' | tee -a "$RECORD"
else
  printf '[PENDING] IIS alert enabled; verify signature and incident delivery separately\n' | tee -a "$RECORD"
fi
printf '========================================\n  Validation checks passed\n========================================\n'
