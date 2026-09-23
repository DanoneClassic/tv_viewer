#!/usr/bin/env bash
# Blocks `git commit` on main (see skill git-workflow). The initial commit (unborn HEAD) is allowed.
set -euo pipefail
input="$(cat)"
cmd="$(printf '%s' "$input" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("tool_input",{}).get("command",""))')"
case "$cmd" in
  *"git commit"*) ;;
  *) exit 0 ;;
esac
dir="$(printf '%s' "$input" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("cwd","."))')"
git -C "$dir" rev-parse --verify -q HEAD >/dev/null || exit 0
branch="$(git -C "$dir" symbolic-ref --short -q HEAD || true)"
if [ "$branch" = "main" ]; then
  echo "Blocked: direct commits to main are not allowed. Create a branch: git checkout -b feature/<task-id>-<slug>" >&2
  exit 2
fi
