#!/usr/bin/env bash
# PreToolUse(Edit|Write|MultiEdit): blocks ADDING skip markers to test files (never weaken a test).
set -euo pipefail
input="$(cat)"
verdict="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, re, sys

TEST_PATH = re.compile(r"(^|/)(Tests?|tests?)/|/src/test/|Tests?\.(kt|swift)$")
MARKER = re.compile(r"@Disabled|@Ignore\b|XCTSkip|\.disabled\(")

try:
    ti = json.load(sys.stdin).get("tool_input", {})
    path = ti.get("file_path", "")
    if not TEST_PATH.search(path) or path.endswith(".md"):
        print("ok"); sys.exit()
    added = [ti.get("new_string", ""), ti.get("content", "")]
    added += [e.get("new_string", "") for e in ti.get("edits", [])]
    old = ti.get("old_string", "")
    for text in added:
        # count markers so that a marker merely kept from old_string is not "added"
        if len(MARKER.findall(text or "")) > len(MARKER.findall(old)):
            print("block"); sys.exit()
except (ValueError, AttributeError, TypeError):
    pass
print("ok")
')"
if [ "$verdict" = "block" ]; then
  echo "Blocked: adding @Disabled / .disabled( / @Ignore / XCTSkip to a test is not allowed. Fix the test or the code instead." >&2
  exit 2
fi
