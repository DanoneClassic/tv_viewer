"""Test-run summary shared by all parsers, and the one-line rendering."""

import re
from dataclasses import dataclass


@dataclass(frozen=True)
class Summary:
    passed: int = 0
    failed: int = 0
    first_name: str = ""
    first_error: str = ""


_ERROR_LINE = re.compile(r"error", re.IGNORECASE)


def format_line(summary: Summary, exit_code: int, text: str) -> str:
    # The exit code is the source of truth; parsed counts only decorate it.
    if exit_code == 0:
        return f"PASS {summary.passed}"
    if summary.failed > 0:
        return _fail(summary.failed, summary.first_name, summary.first_error)
    return _fail(1, "build", _first_error_line(text) or f"exit code {exit_code}")


def _fail(count: int, name: str, error: str) -> str:
    suffix = f": {error}" if error else ""
    return f"FAIL {count}: {name}{suffix}"


def _first_error_line(text: str) -> str:
    for line in text.splitlines():
        if _ERROR_LINE.search(line):
            return line.strip()
    return ""
