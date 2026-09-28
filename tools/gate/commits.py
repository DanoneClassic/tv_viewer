"""Commit-history checks: TDD order per scope and Conventional Commit format."""

import re
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

ALLOWED_TYPES = ("test", "feat", "refactor", "fix", "docs", "chore", "build")
LOG_FORMAT = "%B%x1e"  # full message (not just subject), records split by 0x1e

_HEADER = re.compile(r"^(?P<type>[a-z]+)\((?P<scope>[^()\s]+)\): (?P<name>\S.*)$")
_TRAILER = re.compile(r"^[A-Za-z][A-Za-z-]*: .+$", re.MULTILINE)


@dataclass(frozen=True)
class Commit:
    message: str


def parse_git_log(raw: str) -> List[Commit]:
    records = [record.strip("\n") for record in raw.split("\x1e")]
    return [Commit(record) for record in records if record.strip()]


def _type_and_scope(commit: Commit) -> Optional[Tuple[str, str]]:
    match = _HEADER.match(commit.message.strip().split("\n", 1)[0])
    if match is None or match.group("type") not in ALLOWED_TYPES:
        return None
    return match.group("type"), match.group("scope")


def check_tdd_order(commits: List[Commit]) -> List[str]:
    """`commits` are oldest first. The first test of a scope must precede its first feat."""
    first_test: Dict[str, int] = {}
    first_feat: Dict[str, int] = {}
    for index, commit in enumerate(commits):
        parsed = _type_and_scope(commit)
        if parsed is None:
            continue
        kind, scope = parsed
        if kind == "test":
            first_test.setdefault(scope, index)
        elif kind == "feat":
            first_feat.setdefault(scope, index)
    problems = []
    for scope in sorted(first_feat):
        if scope not in first_test:
            problems.append(f"scope '{scope}': feat without a preceding test commit")
        elif first_feat[scope] < first_test[scope]:
            problems.append(f"scope '{scope}': first feat precedes first test")
    return problems


def check_format(commits: List[Commit]) -> List[str]:
    problems = []
    for commit in commits:
        message = commit.message.strip()
        subject = message.split("\n", 1)[0]
        if _type_and_scope(commit) is None:
            problems.append(f"'{subject}': not `type(scope): Name` with an allowed type")
        if "\n" in message:
            problems.append(f"'{subject}': message has more than one line")
        if _TRAILER.search(message.split("\n", 1)[1] if "\n" in message else ""):
            problems.append(f"'{subject}': message contains a trailer")
    return problems
