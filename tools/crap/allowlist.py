"""A tiny parser for the CRAP allowlist format.

Python 3.9 has no ``tomllib``, and the allowlist only ever needs a flat list
of ``[[allow]]`` tables with string keys, so we parse just that subset
instead of depending on a third-party TOML library.

    [[allow]]
    file = "mac/Sources/CastProtocol/*.swift"
    function = "decodeLegacyHeader"
    reason = "kept for backward compat"
"""

from dataclasses import dataclass
from fnmatch import fnmatch
from typing import List


@dataclass(frozen=True)
class AllowlistEntry:
    file: str
    function: str
    reason: str


def parse_allowlist(text: str) -> List[AllowlistEntry]:
    return [_to_entry(_parse_block(block)) for block in _split_into_blocks(text)]


def _split_into_blocks(text: str) -> List[List[str]]:
    blocks: List[List[str]] = []
    current = None
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not _is_significant(line):
            continue
        if line == "[[allow]]":
            current = []
            blocks.append(current)
            continue
        if current is not None:
            current.append(line)
    return blocks


def _is_significant(line: str) -> bool:
    if not line:
        return False
    return not line.startswith("#")


def _parse_block(lines: List[str]) -> dict:
    return dict(_parse_key_value(line) for line in lines)


def _parse_key_value(line: str):
    key, _, raw_value = line.partition("=")
    key = key.strip()
    value = raw_value.strip().strip('"')
    return key, value


def _to_entry(fields: dict) -> AllowlistEntry:
    return AllowlistEntry(
        file=fields.get("file", ""),
        function=fields.get("function", ""),
        reason=fields.get("reason", ""),
    )


class Allowlist:
    def __init__(self, entries: List[AllowlistEntry]):
        self._entries = entries

    def matches(self, file: str, function: str) -> bool:
        return self.matching_entry(file, function) is not None

    def matching_entry(self, file: str, function: str):
        for entry in self._entries:
            if fnmatch(function, entry.function) and fnmatch(file, entry.file):
                return entry
        return None

    @classmethod
    def from_file(cls, path) -> "Allowlist":
        with open(path, "r", encoding="utf-8") as handle:
            return cls(parse_allowlist(handle.read()))

    @classmethod
    def empty(cls) -> "Allowlist":
        return cls([])
