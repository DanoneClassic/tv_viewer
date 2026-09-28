#!/usr/bin/env bash
# Runs archlint after Swift/Kotlin edits, prints violations to stderr with exit 2
set -euo pipefail
input="$(cat)"
python3 -c '
import json, re, sys, subprocess, os
data = json.load(sys.stdin)
path = data.get("file_path", "")
cwd = data.get("cwd", ".")
# Only check Swift and Kotlin files
if not re.search(r"\.(swift|kt)$", path):
    sys.exit(0)
# Run archlint quietly, capture violations
result = subprocess.run(
    ["python3", "-m", "tools.archlint", "--config", "tools/archlint/layers.toml", "--root", "."],
    cwd=cwd,
    capture_output=True,
    text=True,
)
# archlint exits with 1 if there are violations
if result.returncode == 0:
    sys.exit(0)
# Print violations to stderr and exit with 2
if result.stderr:
    sys.stderr.write(result.stderr)
sys.exit(2)
' <<< "$input"
