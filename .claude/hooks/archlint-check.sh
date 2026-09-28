#!/usr/bin/env bash
# PostToolUse(Edit|Write|MultiEdit): runs archlint after Swift/Kotlin edits.
# Silent on success; violations go to stderr with exit 2 so Claude sees and fixes them.
set -euo pipefail
input="$(cat)"
parsed="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("tool_input", {}).get("file_path", ""))
    print(d.get("cwd", "."))
except (ValueError, AttributeError):
    print(""); print(".")
')"
path="$(printf '%s\n' "$parsed" | sed -n 1p)"
cwd="$(printf '%s\n' "$parsed" | sed -n 2p)"
case "$path" in
  *.swift|*.kt) ;;
  *) exit 0 ;;
esac
root="${CLAUDE_PROJECT_DIR:-$cwd}"
cd "$root"
start="$(/usr/bin/python3 -c 'import time; print(int(time.time()*1000))')"
set +e
out="$(python3 -m tools.archlint --config tools/archlint/layers.toml --root . 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] && exit 0
end="$(/usr/bin/python3 -c 'import time; print(int(time.time()*1000))')"
{ printf '%s\n' "$out"; echo "archlint: violations after editing $path ($((end - start)) ms)"; } >&2
exit 2
