"""Behaviour tests for the minimal TOML subset parser used by archlint.

We target Python 3.9, which has no tomllib, and the config format we need
is a small subset of TOML: arrays of tables ([[layer]]), string keys,
(possibly multi-line) string arrays, and comments. Rather than pull in a
third-party dependency, archlint ships its own tiny parser for exactly
this subset.
"""

from tools.archlint.toml_lite import TomlError, loads


def test_parses_simple_string_key():
    doc = loads('name = "domain"\n')
    assert doc["name"] == "domain"


def test_parses_inline_string_array():
    doc = loads('allow = ["Foundation", "CryptoKit"]\n')
    assert doc["allow"] == ["Foundation", "CryptoKit"]


def test_parses_array_of_tables_with_multiple_entries():
    text = (
        "[[layer]]\n"
        'name = "domain"\n'
        "\n"
        "[[layer]]\n"
        'name = "protocol"\n'
    )
    doc = loads(text)
    assert [layer["name"] for layer in doc["layer"]] == ["domain", "protocol"]


def test_keys_after_a_table_header_belong_to_that_table():
    text = (
        "[[layer]]\n"
        'name = "domain"\n'
        'allow = ["Foundation"]\n'
        "[[layer]]\n"
        'name = "protocol"\n'
        'allow = ["CryptoKit"]\n'
    )
    doc = loads(text)
    assert doc["layer"][0] == {"name": "domain", "allow": ["Foundation"]}
    assert doc["layer"][1] == {"name": "protocol", "allow": ["CryptoKit"]}


def test_parses_multi_line_string_array():
    text = (
        "allow = [\n"
        '  "Foundation",\n'
        '  "kotlin.*",\n'
        "]\n"
    )
    doc = loads(text)
    assert doc["allow"] == ["Foundation", "kotlin.*"]


def test_ignores_full_line_and_trailing_comments():
    text = (
        "# a top-level comment\n"
        'name = "domain"  # trailing comment\n'
    )
    doc = loads(text)
    assert doc["name"] == "domain"


def test_ignores_blank_lines():
    doc = loads('\n\nname = "domain"\n\n')
    assert doc["name"] == "domain"


def test_empty_document_yields_empty_dict():
    assert loads("") == {}


def test_unparseable_line_raises_toml_error():
    try:
        loads("this is not toml\n")
    except TomlError:
        return
    raise AssertionError("expected TomlError")
