#!/usr/bin/env bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
parse_options validate "$@"
discover
start_record
if [[ "$BASELINE" == true ]]; then
  check_baseline
  printf '\nGuest baseline: pool Started and local HTTP 200.\n' | tee -a "$RECORD"
fi
check_ownership true
printf '\n## Event evidence\n\n```json\n' >> "$RECORD"
check_events | tee -a "$RECORD"
printf '```\n' >> "$RECORD"
if [[ "$ALERT_ENABLED" == false ]]; then
  printf '\nEvent ingestion verified; alert remains disabled. Fault signature and alert delivery are not yet proven.\n' | tee -a "$RECORD"
else
  printf '\nEvent ingestion verified; alert enabled. Confirm the deployed signature and actual incident delivery separately.\n' | tee -a "$RECORD"
fi
