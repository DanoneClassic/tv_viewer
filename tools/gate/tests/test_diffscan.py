import pytest

from tools.gate.diffscan import scan_added_lines

# Markers are assembled so this very file is not flagged when the gate scans its own branch.
MARKERS = [
    "@" + "Disabled",
    "@" + "Ignore",
    "XCT" + "Skip",
    "test." + "disabled(",
    "@pytest.mark." + "skip",
    "it." + "skip(",
    "pytest." + "skip(",
]


def diff(path, *added, context=()):
    body = "\n".join(["+" + line for line in added] + list(context))
    return f"diff --git a/{path} b/{path}\n--- a/{path}\n+++ b/{path}\n@@ -1,0 +10,{len(added)} @@\n{body}\n"


@pytest.mark.parametrize("marker", MARKERS)
def test_flags_disable_marker_added_in_a_test_file(marker):
    found = scan_added_lines(diff("tv/domain/src/test/FooTest.kt", "x", marker + " fun a()"))
    assert len(found) == 1
    assert found[0].startswith("tv/domain/src/test/FooTest.kt:11: ")


def test_reports_path_and_line_number_of_the_added_line():
    found = scan_added_lines(diff("mac/Tests/FooTests.swift", "ok", "ok", "try " + "XCT" + "Skip()"))
    assert found == ["mac/Tests/FooTests.swift:12: XCT" + "Skip"]


def test_ignores_markers_in_non_test_files():
    assert scan_added_lines(diff("docs/notes.md", "@" + "Disabled is banned")) == []


def test_ignores_removed_and_context_lines():
    text = diff("tools/x/tests/test_a.py", "fine", context=(" @" + "Disabled", "-@" + "Ignore"))
    assert scan_added_lines(text) == []


def test_clean_test_file_passes():
    assert scan_added_lines(diff("tools/x/tests/test_a.py", "def test_a(): pass")) == []


def test_line_numbers_follow_multiple_files_and_hunks():
    text = diff("a/tests/t.py", "x") + diff("b/tests/t.py", "y", "@pytest.mark." + "skip")
    assert scan_added_lines(text) == ["b/tests/t.py:11: @pytest.mark." + "skip"]
