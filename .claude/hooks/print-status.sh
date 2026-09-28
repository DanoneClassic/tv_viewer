#!/usr/bin/env bash
# SessionStart: prints exactly two lines, current branch and next ready task. Never fails.
set -uo pipefail
input="$(cat 2>/dev/null || true)"
cwd="$(printf '%s' "$input" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("cwd","."))' 2>/dev/null || echo .)"
root="${CLAUDE_PROJECT_DIR:-$cwd}"
branch="$(git -C "$root" symbolic-ref --short -q HEAD 2>/dev/null || true)"
task="$(cd "$root" 2>/dev/null && python3 -m tools.plan next 2>/dev/null | head -1 || true)"
echo "branch: ${branch:-unknown}"
task="${task:-no ready task}"
echo "next: ${task:0:100}"
exit 0
