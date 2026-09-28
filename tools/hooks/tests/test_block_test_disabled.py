"""block-test-disabled: block adding skip markers to test files (Edit, Write, MultiEdit)."""

import pytest

from tools.hooks.tests.hookrun import edit_payload, multiedit_payload, run, write_payload

HOOK = "block-test-disabled.sh"
TEST_PATHS = ["mac/Tests/CastDomainTests/FooTests.swift", "tv/domain/src/test/kotlin/FooTest.kt",
              "mac/Tests/X/Bar.swift", "tv/x/FooTest.kt"]
MARKERS = ["@Disabled", "@Test @Disabled(\"x\")", "@Ignore", "try XCTSkip(\"no\")",
           "@Test(.disabled(\"flaky\"))"]


@pytest.mark.parametrize("path", TEST_PATHS)
@pytest.mark.parametrize("marker", MARKERS)
def test_blocks_edit_adding_marker(path, marker):
    rc, _, err = run(HOOK, edit_payload(path, "x\n" + marker + "\nfun f()"))
    assert rc == 2 and err.strip()


def test_blocks_write_with_marker():
    assert run(HOOK, write_payload("tv/a/src/test/FooTest.kt", "@Disabled\nclass A"))[0] == 2


def test_blocks_multiedit_when_any_edit_adds_marker():
    payload = multiedit_payload("mac/Tests/FooTests.swift", ["ok", "@Test(.disabled(\"x\"))"])
    assert run(HOOK, payload)[0] == 2


def test_allows_multiedit_and_write_without_marker():
    assert run(HOOK, multiedit_payload("mac/Tests/FooTests.swift", ["a", "b"]))[0] == 0
    assert run(HOOK, write_payload("mac/Tests/FooTests.swift", "func a() {}"))[0] == 0


def test_allows_removing_marker():
    assert run(HOOK, edit_payload("mac/Tests/FooTests.swift", "func a() {}", old="@Disabled\nfunc a() {}"))[0] == 0


def test_allows_marker_that_was_already_present_and_stays():
    old = "@Disabled\nfunc a() {}"
    assert run(HOOK, edit_payload("mac/Tests/FooTests.swift", old + "\n// more", old=old))[0] == 0


@pytest.mark.parametrize("path", ["mac/Sources/CastDomain/Foo.swift", "docs/testing.md",
                                  "tv/domain/src/main/kotlin/Foo.kt", "README.md"])
def test_allows_markers_in_non_test_files_and_docs(path):
    assert run(HOOK, edit_payload(path, "@Disabled .disabled( @Ignore XCTSkip"))[0] == 0


def test_allows_test_edit_without_marker():
    assert run(HOOK, edit_payload("mac/Tests/FooTests.swift", "#expect(a == b)"))[0] == 0
