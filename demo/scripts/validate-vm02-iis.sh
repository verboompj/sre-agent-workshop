#!/usr/bin/env bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
parse_options validate "$@"
discover
start_record
printf '========================================\n  VM02 IIS Demo - Validation\n========================================\n'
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
