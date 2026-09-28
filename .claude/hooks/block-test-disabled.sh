#!/usr/bin/env bash
# Blocks edits that add @Disabled, .disabled(, @Ignore, XCTSkip to test files
set -euo pipefail
input="$(cat)"
verdict="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, re, sys
data = json.load(sys.stdin)
path = data.get("file_path", "")
new_content = data.get("new_string", "")
# Patterns to detect test files (from tools/gate/diffscan.py)
test_pattern = r"(^|/)(tests?|Tests?|test)/|Tests?\.(kt|swift|java)$|(^|/)test_[^/]*\.py$|_test\.py$"
if not re.search(test_pattern, path):
    print("ok"); sys.exit()
# Patterns for disabled markers (from tools/gate/diffscan.py)
markers = r"@Disabled|@Ignore\b|XCTSkip|\.disabled\b|@pytest\.mark\.skip|\bpytest\.skip\(|\.skip\("
if re.search(markers, new_content):
    # Check if it was there before (allow removal)
    old_content = data.get("old_string", "")
    if re.search(markers, old_content):
        print("ok"); sys.exit()
    print("block"); sys.exit()
print("ok")
')"
if [ "$verdict" = "block" ]; then
  echo "Blocked: adding test disabled markers (@Disabled, .disabled, @Ignore, XCTSkip, etc.) to test files is not allowed." >&2
  exit 2
fi
