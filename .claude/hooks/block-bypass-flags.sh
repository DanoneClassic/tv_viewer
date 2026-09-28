#!/usr/bin/env bash
# Blocks git commit/push with bypass flags: --no-verify, -n, --no-gpg-sign
set -euo pipefail
input="$(cat)"
verdict="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, re, sys
data = json.load(sys.stdin)
cmd = data.get("tool_input", {}).get("command", "")
# Check for git commit or push
if not re.search(r"git(?:\s+-C\s+\S+)?\s+(?:commit|push)\b", cmd):
    print("ok"); sys.exit()
# Check for bypass flags
if re.search(r"--no-verify", cmd):
    print("block:no-verify"); sys.exit()
if re.search(r"\s-n\b", cmd):
    print("block:-n"); sys.exit()
if re.search(r"--no-gpg-sign", cmd):
    print("block:no-gpg-sign"); sys.exit()
print("ok")
')"
if [ "$verdict" != "ok" ]; then
  reason="${verdict#block:}"
  echo "Blocked: git commit/push with $reason is not allowed." >&2
  exit 2
fi
