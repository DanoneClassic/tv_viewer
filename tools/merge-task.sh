#!/bin/bash
set -euo pipefail

# Merge a feature branch after gate approval.
# Usage: tools/merge-task.sh <branch>
# Exit codes: 0 = success, 1 = gate REJECT or precondition violation, 2 = usage or input error.

if [ $# -ne 1 ]; then
    echo "usage: tools/merge-task.sh <branch>" >&2
    exit 2
fi

BRANCH="$1"
ROOT="${ROOT:-.}"

python3 -m tools.mergetask "$BRANCH" --root "$ROOT"
