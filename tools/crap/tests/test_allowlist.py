from tools.crap.allowlist import Allowlist, AllowlistEntry, parse_allowlist


def test_parses_entries_from_simple_toml_like_format():
    text = """
[[allow]]
file = "mac/Sources/CastProtocol/*.swift"
function = "decodeLegacyHeader"
reason = "kept for backward compat"

[[allow]]
file = "tv/domain/*.kt"
function = "legacyParse"
reason = "pending removal in T4"
"""
    entries = parse_allowlist(text)
    assert entries == [
        AllowlistEntry(file="mac/Sources/CastProtocol/*.swift", function="decodeLegacyHeader", reason="kept for backward compat"),
        AllowlistEntry(file="tv/domain/*.kt", function="legacyParse", reason="pending removal in T4"),
    ]


def test_empty_text_gives_no_entries():
    assert parse_allowlist("") == []


def test_allowlist_matches_by_glob_and_function_name():
    allowlist = Allowlist([
        AllowlistEntry(file="mac/Sources/CastProtocol/*.swift", function="decodeLegacyHeader", reason="x"),
    ])
    assert allowlist.matches(file="mac/Sources/CastProtocol/Header.swift", function="decodeLegacyHeader") is True
    assert allowlist.matches(file="mac/Sources/CastProtocol/Header.swift", function="other") is False
    assert allowlist.matches(file="mac/Sources/Other/Header.swift", function="decodeLegacyHeader") is False


def test_allowlist_function_pattern_can_also_be_a_glob():
    allowlist = Allowlist([
        AllowlistEntry(file="*", function="legacy*", reason="x"),
    ])
    assert allowlist.matches(file="anything.swift", function="legacyParse") is True
    assert allowlist.matches(file="anything.swift", function="modernParse") is False
