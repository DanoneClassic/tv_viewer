#!/usr/bin/env bash
# Blocks `git commit` on main (see skill git-workflow).
# Allowed: the initial commit (unborn HEAD) and commands that switch to a new branch before committing.
set -euo pipefail
input="$(cat)"
verdict="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, re, subprocess, sys
data = json.load(sys.stdin)
cmd = data.get("tool_input", {}).get("command", "")
cwd = data.get("cwd", ".")
seg = r"(?:^|[;&|(]\s*|\n\s*)"
commit = re.search(seg + r"git(?:\s+-C\s+\S+)?\s+commit\b", cmd)
if not commit:
    print("ok"); sys.exit()
switch = re.search(seg + r"git(?:\s+-C\s+\S+)?\s+(?:checkout|switch)\s+(?:-[a-zA-Z-]+\s+)*(?:-b|-c|--create)\b", cmd)
if switch and switch.start() < commit.start():
    print("ok"); sys.exit()
def git(*a):
    return subprocess.run(["git", "-C", cwd, *a], capture_output=True, text=True)
if git("rev-parse", "--verify", "-q", "HEAD").returncode != 0:
    print("ok"); sys.exit()
print("block" if git("symbolic-ref", "--short", "-q", "HEAD").stdout.strip() == "main" else "ok")
')"
if [ "$verdict" = "block" ]; then
  echo "Blocked: direct commits to main are not allowed. Create a branch: git checkout -b feature/<task-id>-<slug>" >&2
  exit 2
fi
