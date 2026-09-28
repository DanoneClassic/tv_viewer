#!/usr/bin/env bash
# Stop: refuses to finish while the last `make test-tools` run (reports/test-tools.log) failed.
# Fails open: no/unreadable log, or stop_hook_active (already continuing because of this hook).
set -euo pipefail
input="$(cat)"
parsed="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print("1" if d.get("stop_hook_active") else "0")
    print(d.get("cwd", "."))
except (ValueError, AttributeError):
    print("0"); print(".")
')"
[ "$(printf '%s\n' "$parsed" | sed -n 1p)" = "1" ] && exit 0
cwd="$(printf '%s\n' "$parsed" | sed -n 2p)"
log="${CLAUDE_PROJECT_DIR:-$cwd}/reports/test-tools.log"
[ -f "$log" ] && [ -r "$log" ] || exit 0
summary="$(grep -v '^[[:space:]]*$' "$log" 2>/dev/null | tail -1 || true)"
if printf '%s' "$summary" | grep -Eq '[0-9]+ (failed|errors?)'; then
  echo "Blocked: tests are red ($summary). Fix them, run make test-tools, then finish." >&2
  exit 2
fi
exit 0
