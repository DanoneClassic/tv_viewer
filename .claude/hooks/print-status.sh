#!/usr/bin/env bash
# Prints current branch and next-ready-task from tools/plan
set -euo pipefail
input="$(cat)"
cwd="$(printf '%s' "$input" | /usr/bin/python3 -c 'import json, sys; print(json.load(sys.stdin).get("cwd", "."))')"
# Print branch (tolerate errors silently)
branch=$(cd "$cwd" && git symbolic-ref --short -q HEAD 2>/dev/null || echo "unknown")
echo "$branch"
# Print next task (tolerate errors silently)
task=$(cd "$cwd" && python3 -m tools.plan next 2>/dev/null || echo "no task")
echo "$task"
