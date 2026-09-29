import os
import sys

from tools.quiet.cli import main

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def run(tmp_path, capsys, *args):
    code = main(["--reports-dir", str(tmp_path)] + list(args))
    return code, capsys.readouterr().out


def python_cmd(script):
    return ["--", sys.executable, "-c", script]


def test_success_prints_one_pass_line_and_writes_full_log(tmp_path, capsys):
    script = "print('1 passed in 0.01s'); print('noise')"
    code, out = run(tmp_path, capsys, "--name", "t", "--parser", "pytest", *python_cmd(script))
    assert code == 0
    assert out == "PASS 1\n"
    assert (tmp_path / "t.log").read_text().splitlines() == ["1 passed in 0.01s", "noise"]


def test_failure_preserves_exit_code_and_summarises(tmp_path, capsys):
    script = (
        "import sys; print('FAILED a.py::t - AssertionError: no'); "
        "print('1 failed in 0.01s'); sys.exit(1)"
    )
    code, out = run(tmp_path, capsys, "--name", "t", "--parser", "pytest", *python_cmd(script))
    assert code == 1
    assert out == "FAIL 1: a.py::t: AssertionError: no\n"


def test_stderr_is_captured_into_the_log(tmp_path, capsys):
    script = "import sys; sys.stderr.write('oops\\n'); sys.exit(4)"
    code, out = run(tmp_path, capsys, "--name", "t", "--parser", "gradle", *python_cmd(script))
    assert code == 4
    assert "oops" in (tmp_path / "t.log").read_text()
    assert out.startswith("FAIL 1: build:")


def test_junit_glob_supplies_pass_count_for_gradle(tmp_path, capsys):
    glob = os.path.join(FIXTURES, "gradle_junit.xml")
    code, out = run(tmp_path, capsys, "--name", "t", "--parser", "gradle", "--junit-glob", glob, *python_cmd("pass"))
    assert (code, out) == (0, "PASS 4\n")


def test_missing_command_is_a_usage_error(tmp_path, capsys):
    code, _ = run(tmp_path, capsys, "--name", "t", "--parser", "pytest", "--", "definitely-not-a-command-xyz")
    assert code == 2


def test_no_command_is_a_usage_error(tmp_path, capsys):
    code, _ = run(tmp_path, capsys, "--name", "t", "--parser", "pytest")
    assert code == 2


def test_unknown_parser_is_a_usage_error(tmp_path, capsys):
    code, _ = run(tmp_path, capsys, "--name", "t", "--parser", "nope", *python_cmd("pass"))
    assert code == 2


def test_gradle_quiet_failure_names_failing_test_from_junit_xml(tmp_path, capsys):
    # Real `gradlew --quiet test` output carries no per-test FAILED lines, only the JUnit XML does.
    log = os.path.join(FIXTURES, "gradle_quiet_fail.txt")
    xml = os.path.join(FIXTURES, "gradle_junit_fail.xml")
    script = f"import sys; print(open({log!r}).read()); sys.exit(1)"
    code, out = run(tmp_path, capsys, "--name", "t", "--parser", "gradle", "--junit-glob", xml, *python_cmd(script))
    assert code == 1
    assert out == (
        "FAIL 1: dev.tvcast.transport.ControlConnectionTest."
        "close stops reading at once while queued frames are still being written()"
        ": [still flushing to the peer] Expecting value to be false but was true\n"
    )
