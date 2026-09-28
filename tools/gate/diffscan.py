"""Scan added diff lines in test files for markers that switch a test off."""

import re
from typing import List

_MARKERS = re.compile(
    r"@Disabled|@Ignore\b|XCTSkip|\.disabled\b|@pytest\.mark\.skip|\bpytest\.skip\(|\.skip\("
)
_TEST_PATH = re.compile(r"(^|/)(tests?|Tests?|test)/|Tests?\.(kt|swift|java)$|(^|/)test_[^/]*\.py$|_test\.py$")
_HUNK = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)")


def scan_added_lines(diff: str) -> List[str]:
    findings: List[str] = []
    path = ""
    line_no = 0
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line[4:].split("\t")[0]
            path = path[2:] if path.startswith("b/") else path
        elif line.startswith("@@"):
            hunk = _HUNK.match(line)
            line_no = int(hunk.group(1)) if hunk else 0
        elif line.startswith("+"):
            match = _MARKERS.search(line[1:])
            if match and _TEST_PATH.search(path):
                findings.append(f"{path}:{line_no}: {match.group(0)}")
            line_no += 1
        elif line.startswith(" "):
            line_no += 1
    return findings
