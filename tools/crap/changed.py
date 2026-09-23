"""Which lines changed since a git ref, for the --changed-since gate.

Parses ``git diff -U0 <ref>`` (no context lines, so every hunk is exactly
the changed lines) into a per-file set of changed line numbers on the
*new* (working tree) side, which is what lizard/JaCoCo line numbers refer
to.
"""

import re
import subprocess
from typing import Dict, Set

_HUNK_HEADER = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")


def changed_lines_from_diff(diff_text: str) -> Dict[str, Set[int]]:
    changed: Dict[str, Set[int]] = {}
    current_file = None
    for line in diff_text.splitlines():
        if line.startswith("+++ "):
            current_file = _parse_new_file_path(line)
            continue
        match = _HUNK_HEADER.match(line)
        if match and current_file is not None:
            changed.setdefault(current_file, set()).update(_hunk_lines(match))
    return changed


def _parse_new_file_path(line: str):
    path = line[len("+++ "):].strip()
    if path == "/dev/null":
        return None
    if path.startswith("b/"):
        path = path[2:]
    return path


def _hunk_lines(match) -> Set[int]:
    new_start = int(match.group(1))
    new_count = int(match.group(2)) if match.group(2) is not None else 1
    if new_count == 0:
        return {new_start}
    return set(range(new_start, new_start + new_count))


def span_intersects_changed(changed_line_numbers: Set[int], start_line: int, end_line: int) -> bool:
    return any(start_line <= line <= end_line for line in changed_line_numbers)


def git_changed_lines(ref: str, cwd: str) -> Dict[str, Set[int]]:
    result = subprocess.run(
        ["git", "diff", "-U0", ref],
        cwd=cwd,
        check=True,
        capture_output=True,
        text=True,
    )
    return changed_lines_from_diff(result.stdout)
