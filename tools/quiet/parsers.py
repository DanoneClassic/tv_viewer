"""Extract a Summary from raw test-runner output (pytest, swift test, Gradle/JUnit)."""

import re
from typing import Dict, List, Tuple

from tools.quiet.summary import Summary

_PYTEST_FAILED = re.compile(r"^(?:FAILED|ERROR) (\S+)(?: - (.*))?$", re.MULTILINE)
_PYTEST_COUNT = re.compile(r"(\d+) (passed|failed|error|errors)\b")

_SWIFT_ISSUE = re.compile(r"^✘ Test (.+?) recorded an issue at (.+)$", re.MULTILINE)
_SWIFT_RUN = re.compile(r"Test run with (\d+) tests? (?:passed|failed)")
_XCTEST_ERROR = re.compile(r"^.*?: error: -\[(\S+) (\S+)\] : (.*)$", re.MULTILINE)
_XCTEST_EXECUTED = re.compile(r"Executed (\d+) tests?, with (\d+) failures?")

_GRADLE_FAILED = re.compile(r"^(\S.*?) > (.+) FAILED$")
_GRADLE_TOTALS = re.compile(r"(\d+) tests? completed, (\d+) failed")


def parse_pytest(text: str) -> Summary:
    counts = _pytest_counts(text)
    failed = counts["failed"] + counts["error"] + counts["errors"]
    first = _PYTEST_FAILED.search(text)
    name, error = (first.group(1), first.group(2) or "") if first else ("", "")
    return Summary(passed=counts["passed"], failed=failed, first_name=name, first_error=error)


def _pytest_counts(text: str) -> Dict[str, int]:
    counts = {"passed": 0, "failed": 0, "error": 0, "errors": 0}
    for number, kind in _PYTEST_COUNT.findall(text):
        counts[kind] = int(number)
    return counts


def parse_swift(text: str) -> Summary:
    failures = _swift_testing_failures(text) + _xctest_failures(text)
    failed_names = {name for name, _ in failures}
    first_name, first_error = failures[0] if failures else ("", "")
    return Summary(
        passed=max(_swift_total(text) - len(failed_names), 0),
        failed=len(failed_names),
        first_name=first_name,
        first_error=first_error,
    )


def _swift_testing_failures(text: str) -> List[Tuple[str, str]]:
    return [(m.group(1), m.group(2)) for m in _SWIFT_ISSUE.finditer(text)]


def _xctest_failures(text: str) -> List[Tuple[str, str]]:
    return [(f"{m.group(1)} {m.group(2)}", m.group(3)) for m in _XCTEST_ERROR.finditer(text)]


def _swift_total(text: str) -> int:
    total = sum(int(m.group(1)) for m in _SWIFT_RUN.finditer(text))
    executed = _XCTEST_EXECUTED.findall(text)
    if executed:
        # XCTest prints per-suite lines followed by the overall total last.
        total += int(executed[-1][0])
    return total


def parse_gradle(text: str) -> Summary:
    failures = _gradle_failures(text.splitlines())
    completed = sum(int(m.group(1)) for m in _GRADLE_TOTALS.finditer(text))
    first_name, first_error = failures[0] if failures else ("", "")
    return Summary(
        passed=max(completed - len(failures), 0),
        failed=len(failures),
        first_name=first_name,
        first_error=first_error,
    )


def _gradle_failures(lines: List[str]) -> List[Tuple[str, str]]:
    failures = []
    for index, line in enumerate(lines):
        match = _GRADLE_FAILED.match(line)
        if match:
            error = lines[index + 1].strip() if index + 1 < len(lines) else ""
            failures.append((f"{match.group(1)}.{match.group(2)}", error))
    return failures


PARSERS = {"pytest": parse_pytest, "swift": parse_swift, "gradle": parse_gradle}
