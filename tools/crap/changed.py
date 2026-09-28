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


def lines_for_file(changed_lines: Dict[str, Set[int]], file: str) -> Set[int]:
    """Union of changed line numbers for any diff path that resolves to `file`.

    `git diff` paths are repo-relative from the repo root (e.g.
    ``tv/protocol/src/main/kotlin/dev/tvcast/protocol/FrameReassembler.kt``),
    while a coverage tool's own path can be shorter (JaCoCo reports
    ``<package>/<sourcefilename>``, e.g.
    ``dev/tvcast/protocol/FrameReassembler.kt``) or already match exactly
    (the Swift adapter's lizard paths). Treat one path as matching another
    when they are equal or one is a path-boundary suffix of the other, so
    both shapes resolve to the same set of changed lines.
    """
    result: Set[int] = set()
    for diff_path, lines in changed_lines.items():
        if _paths_match(diff_path, file):
            result.update(lines)
    return result


def _paths_match(a: str, b: str) -> bool:
    if a == b:
        return True
    return a.endswith("/" + b) or b.endswith("/" + a)


def git_changed_lines(ref: str, cwd: str) -> Dict[str, Set[int]]:
    # Diff from merge-base(ref, HEAD) to HEAD (the `...` three-dot form),
    # not `ref` directly: a plain two-dot diff compares ref's tree to the
    # working tree, so any commit ref has picked up *after* the branch
    # point (e.g. main moving on while this branch is in flight) shows up
    # as a "changed" line even though this branch never touched it.
    result = subprocess.run(
        ["git", "diff", "-U0", f"{ref}...HEAD"],
        cwd=cwd,
        check=True,
        capture_output=True,
        text=True,
    )
    return changed_lines_from_diff(result.stdout)
