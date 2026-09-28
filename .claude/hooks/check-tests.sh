#!/usr/bin/env bash
# Blocks stopping if make test-tools shows FAIL in reports/test-tools.log
set -euo pipefail
input="$(cat)"
cwd="$(printf '%s' "$input" | /usr/bin/python3 -c 'import json, sys; print(json.load(sys.stdin).get("cwd", "."))')"
log_file="$cwd/reports/test-tools.log"
# If log doesn't exist, allow (no tests run yet)
if [ ! -f "$log_file" ]; then
    exit 0
fi
# Check if log shows FAIL
if grep -q "^FAIL" "$log_file"; then
    reason=$(head -1 "$log_file")
    echo "Blocked: $reason" >&2
    exit 2
fi
exit 0
