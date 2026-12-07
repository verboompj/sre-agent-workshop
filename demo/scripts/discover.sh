#!/usr/bin/env bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
parse_options discover "$@"
discover
start_record
printf '%s\n' "$DISCOVERY"
