import json
import os

from tools.gate.cli import main

GOOD_LOG = "test(x): A\n\x1efeat(x): A\n\x1e"
CLEAN_DIFF = "diff --git a/f.py b/f.py\n--- a/f.py\n+++ b/f.py\n@@ -0,0 +1 @@\n+x\n"


class FakeGit:
    def __init__(self, log=GOOD_LOG, diff=CLEAN_DIFF):
        self.log, self.diff, self.calls = log, diff, []

    def __call__(self, args):
        self.calls.append(args)
        if args[0] == "merge-base":
            return "abc123\n"
        if args[0] == "log":
            return self.log
        return self.diff


def write(root, relative, text):
    path = os.path.join(str(root), relative)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def passing_reports(root):
    write(root, "reports/test-tools.log", "1 passed in 0.01s\n")
    write(root, "reports/gate/status.json", json.dumps({"arch": 0}))


def run(root, *extra, git=None, runner=None):
    return main(["--root", str(root), *extra], git=git or FakeGit(), runner=runner or (lambda cmd: 0))


def test_approve_prints_json_writes_verdict_file_and_exits_zero(tmp_path, capsys):
    passing_reports(tmp_path)
    assert run(tmp_path, "--from-reports") == 0
    printed = json.loads(capsys.readouterr().out)
    assert printed["verdict"] == "APPROVE"
    with open(tmp_path / "reports" / "gate" / "verdict.json", encoding="utf-8") as handle:
        assert json.load(handle) == printed
    assert list(printed["checks"]) == ["tdd_order", "commit_format", "disabled_tests", "tests", "arch", "crap", "mutation"]


def test_reject_exits_one_and_lists_reasons(tmp_path, capsys):
    passing_reports(tmp_path)
    assert run(tmp_path, git=FakeGit(log="feat(x): A\n\x1e")) == 1
    printed = json.loads(capsys.readouterr().out)
    assert printed["verdict"] == "REJECT"
    assert "tdd_order: scope 'x': feat without a preceding test commit" in printed["reasons"]


def test_output_is_deterministic(tmp_path, capsys):
    passing_reports(tmp_path)
    run(tmp_path)
    first = capsys.readouterr().out
    run(tmp_path)
    assert capsys.readouterr().out == first


def test_disabled_test_in_diff_rejects(tmp_path, capsys):
    passing_reports(tmp_path)
    diff = "+++ b/tools/x/tests/test_a.py\n@@ -0,0 +1 @@\n+@pytest.mark." + "skip\n"
    assert run(tmp_path, git=FakeGit(diff=diff)) == 1
    assert "disabled_tests" in capsys.readouterr().out


def test_diffs_against_merge_base_with_base_option(tmp_path):
    passing_reports(tmp_path)
    git = FakeGit()
    run(tmp_path, "--base", "develop", git=git)
    assert ["merge-base", "develop", "HEAD"] in git.calls
    assert any(call[0] == "log" and "abc123..HEAD" in call for call in git.calls)
    assert any(call[0] == "diff" and "abc123" in call for call in git.calls)


def test_missing_reports_reject_rather_than_crash(tmp_path):
    assert run(tmp_path) == 1


def test_crap_and_mutation_reports_are_picked_up(tmp_path, capsys):
    passing_reports(tmp_path)
    bad = [{"file": "a.swift", "function": "a()", "crap": 40, "changed": False, "allowlisted": False}]
    write(tmp_path, "reports/crap/mac/crap.json", json.dumps(bad))
    write(tmp_path, "tv/protocol/build/reports/pitest/mutations.xml", "<mutations><mutation status='SURVIVED'/></mutations>")
    assert run(tmp_path) == 1
    reasons = json.loads(capsys.readouterr().out)["reasons"]
    assert "crap: a.swift a(): CRAP 40 > 30" in reasons
    assert "mutation: tv/protocol: mutation score 0% < 85%" in reasons


def test_git_failure_is_a_usage_error(tmp_path, capsys):
    def broken(args):
        raise RuntimeError("not a git repository")

    assert run(tmp_path, git=broken) == 2
    assert "not a git repository" in capsys.readouterr().err


def test_run_records_crap_and_mutation_failures_without_reports(tmp_path, capsys):
    codes = {"crap": 2, "mutation": 3}
    assert run(tmp_path, "--run", runner=lambda c: codes.get(c[-1], 0)) == 1
    reasons = json.loads(capsys.readouterr().out)["reasons"]
    assert "crap: make crap exit status 2 and no report" in reasons
    assert "mutation: make mutation exit status 3 and no report" in reasons


def test_run_with_clean_targets_and_no_reports_still_approves(tmp_path):
    assert run(tmp_path, "--run") == 0


def test_run_and_from_reports_are_mutually_exclusive(tmp_path):
    assert run(tmp_path, "--run", "--from-reports") == 2


def test_run_executes_make_targets_and_records_exit_codes(tmp_path, capsys):
    commands = []

    def runner(command):
        commands.append(command)
        return 1 if command[-1] == "arch" else 0

    assert run(tmp_path, "--run", runner=runner) == 1
    assert [c[-1] for c in commands] == ["test-tools", "test-mac", "test-tv", "arch", "crap", "mutation"]
    assert all(c[0] == "make" for c in commands)
    reasons = json.loads(capsys.readouterr().out)["reasons"]
    assert "arch: make arch exit status 1" in reasons
    assert "tests: no test results found" not in reasons
