import os

from tools.quiet.parsers import parse_gradle, parse_pytest, parse_swift
from tools.quiet.summary import format_line

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as handle:
        return handle.read()


def test_pytest_pass_counts_passed_tests():
    summary = parse_pytest(fixture("pytest_pass.txt"))
    assert (summary.passed, summary.failed) == (1, 0)


def test_pytest_failure_reports_first_failing_test_and_error():
    summary = parse_pytest(fixture("pytest_fail.txt"))
    assert summary.failed == 1
    assert summary.first_name == "test_a.py::test_bad"
    assert summary.first_error == "AssertionError: boom"


def test_swift_pass_counts_tests_in_run_line():
    summary = parse_swift(fixture("swift_pass.txt"))
    assert (summary.passed, summary.failed) == (2, 0)


def test_swift_failure_reports_test_and_issue():
    summary = parse_swift(fixture("swift_fail.txt"))
    assert summary.failed == 1
    assert summary.first_name == "badThing()"
    assert summary.first_error == "T.swift:4:25: Expectation failed: (one() → 1) == 2"


def test_swift_counts_each_failing_test_once_even_with_many_issues():
    text = (
        "✘ Test a() recorded an issue at T.swift:1:1: Expectation failed: x\n"
        "✘ Test a() recorded an issue at T.swift:2:1: Expectation failed: y\n"
        "✘ Test b() recorded an issue at T.swift:3:1: Expectation failed: z\n"
    )
    summary = parse_swift(text)
    assert summary.failed == 2
    assert summary.first_name == "a()"


def test_swift_xctest_failure_is_recognised():
    text = (
        "/p/T.swift:9: error: -[LTests.FooTests testBar] : XCTAssertEqual failed: (\"1\") is not equal to (\"2\")\n"
        "Test Case '-[LTests.FooTests testBar]' failed (0.001 seconds).\n"
        "\t Executed 3 tests, with 1 failure (0 unexpected) in 0.01 (0.01) seconds\n"
    )
    summary = parse_swift(text)
    assert summary.failed == 1
    assert summary.first_name == "LTests.FooTests testBar"
    assert summary.first_error == "XCTAssertEqual failed: (\"1\") is not equal to (\"2\")"


def test_gradle_failure_lists_first_failing_test_and_error():
    summary = parse_gradle(fixture("gradle_fail.txt"))
    assert summary.failed == 2
    assert summary.passed == 1
    assert summary.first_name == "ReassemblerTest.receiverRequestsKeyframeWhenFrameIsLost()"
    assert summary.first_error == "org.opentest4j.AssertionFailedError: expected: <1> but was: <2>"


def test_gradle_quiet_success_has_no_counts():
    summary = parse_gradle("")
    assert (summary.passed, summary.failed) == (0, 0)


def test_format_line_pass():
    assert format_line(parse_pytest(fixture("pytest_pass.txt")), exit_code=0, text="") == "PASS 1"


def test_format_line_fail_names_first_failure():
    line = format_line(parse_pytest(fixture("pytest_fail.txt")), exit_code=1, text="")
    assert line == "FAIL 1: test_a.py::test_bad: AssertionError: boom"


def test_format_line_nonzero_exit_without_parsed_failure_uses_first_error_line():
    text = "Building\nfoo.swift:3:1: error: cannot find 'x' in scope\nerror: fatalError\n"
    line = format_line(parse_swift(text), exit_code=1, text=text)
    assert line == "FAIL 1: build: foo.swift:3:1: error: cannot find 'x' in scope"


def test_format_line_nonzero_exit_with_empty_output_still_fails():
    assert format_line(parse_gradle(""), exit_code=3, text="") == "FAIL 1: build: exit code 3"


def test_format_line_zero_exit_wins_over_noise():
    text = "✘ Test a() recorded an issue at T.swift:1:1: Expectation failed: x\n"
    assert format_line(parse_swift(text), exit_code=0, text=text).startswith("PASS")
