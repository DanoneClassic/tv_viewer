"""A minimal TOML subset parser.

Python 3.9 has no `tomllib`, and pulling in a third-party TOML library is
not worth it for archlint's tiny config format. This module implements
just enough of TOML to read `layers.toml` and `exceptions.toml`:

- top-level `key = "string"` and `key = ["a", "b"]` pairs
- array-of-tables headers `[[name]]`, whose keys belong to that entry
- string arrays that may span multiple lines
- `#` comments, both full-line and trailing (outside of quotes)

Anything outside this subset (nested tables, numbers, inline tables,
dates, multi-line basic strings, ...) is deliberately unsupported and
raises `TomlError`.
"""

import re

_TABLE_HEADER = re.compile(r"^\[\[(?P<name>[A-Za-z_][A-Za-z0-9_-]*)\]\]$")
_QUOTED_STRING = re.compile(r'"((?:[^"\\]|\\.)*)"')


class TomlError(ValueError):
    """Raised when input text is outside the supported TOML subset."""


def loads(text):
    """Parse `text` and return a plain dict (lists for array-of-tables)."""
    root = {}
    current_table = None
    lines = _strip_comments(text.splitlines())
    index = 0
    while index < len(lines):
        line = lines[index].strip()
        index += 1
        if not line:
            continue

        header = _TABLE_HEADER.match(line)
        if header:
            current_table = {}
            root.setdefault(header.group("name"), []).append(current_table)
            continue

        key, raw_value, index = _read_key_value(line, lines, index)
        target = current_table if current_table is not None else root
        target[key] = raw_value
    return root


def _read_key_value(line, lines, index):
    if "=" not in line:
        raise TomlError(f"expected 'key = value' or '[[table]]', got: {line!r}")
    key, _, rest = line.partition("=")
    key = key.strip()
    rest = rest.strip()
    if not key:
        raise TomlError(f"missing key in line: {line!r}")

    if rest.startswith("["):
        array_text, index = _collect_array_text(rest, lines, index)
        return key, _parse_array(array_text), index
    if rest.startswith('"'):
        return key, _parse_string(rest), index
    raise TomlError(f"unsupported value for key {key!r}: {rest!r}")


def _collect_array_text(first_fragment, lines, index):
    text = first_fragment
    while not _is_balanced(text):
        if index >= len(lines):
            raise TomlError(f"unterminated array starting at: {first_fragment!r}")
        text += " " + lines[index].strip()
        index += 1
    return text, index


def _is_balanced(text):
    return text.count("[") <= text.count("]")


def _parse_array(text):
    inner = text.strip()
    if not (inner.startswith("[") and inner.endswith("]")):
        raise TomlError(f"malformed array: {text!r}")
    return _QUOTED_STRING.findall(inner)


def _parse_string(text):
    match = _QUOTED_STRING.match(text.strip())
    if not match:
        raise TomlError(f"malformed string: {text!r}")
    return match.group(1)


def _strip_comments(lines):
    return [_strip_comment(line) for line in lines]


def _strip_comment(line):
    in_string = False
    for i, char in enumerate(line):
        if _is_unescaped_quote(line, i):
            in_string = not in_string
        elif char == "#" and not in_string:
            return line[:i]
    return line


def _is_unescaped_quote(line, i):
    return line[i] == '"' and not (i > 0 and line[i - 1] == "\\")
