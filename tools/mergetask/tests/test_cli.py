import json
import os
from unittest.mock import Mock

from tools.mergetask.cli import main, parse_branch_name


class FakeGit:
    def __init__(self, gate_approve=True, on_branch="main", is_dirty=False):
        self.gate_approve = gate_approve
        self.on_branch = on_branch
        self.is_dirty = is_dirty
        self.calls = []

    def __call__(self, args):
        self.calls.append(args)
        if args[0] == "rev-parse" and args[1] == "--abbrev-ref":
            return f"{self.on_branch}\n"
        if args[0] == "status" and args[1] == "--porcelain":
            return "M file.txt\n" if self.is_dirty else ""
        if args[0] == "merge":
            return ""
        if args[0] == "branch" and args[1] == "-d":
            return ""
        return ""


class FakeRunner:
    def __init__(self, gate_result=0):
        self.gate_result = gate_result
        self.calls = []

    def __call__(self, cmd):
        self.calls.append(cmd)
        if "tools.gate" in cmd:
            return self.gate_result
        return 0


def gate_verdict(approve=True):
    return {"verdict": "APPROVE" if approve else "REJECT", "reasons": [] if approve else ["test failed"]}


def write_verdict(root, approve=True):
    os.makedirs(os.path.join(root, "reports", "gate"), exist_ok=True)
    with open(os.path.join(root, "reports", "gate", "verdict.json"), "w") as f:
        json.dump(gate_verdict(approve), f)


def run(root, branch, git=None, runner=None, capsys=None):
    return main([branch, "--root", str(root)], git=git or FakeGit(), runner=runner or FakeRunner())


def test_parse_branch_name_extracts_task_id_and_title():
    assert parse_branch_name("feature/T1.2-media-header-codec") == ("T1.2", "media header codec")
    assert parse_branch_name("feature/T0.15-merge-task") == ("T0.15", "merge task")


def test_parse_branch_name_rejects_invalid_format():
    assert parse_branch_name("main") is None
    assert parse_branch_name("feature/bad-name") is None
    assert parse_branch_name("feature/1.2-bad") is None


def test_merge_task_rejects_when_not_on_main(tmp_path, capsys):
    git = FakeGit(on_branch="develop")
    result = run(tmp_path, "feature/T1.2-test", git=git)
    assert result == 1
    assert "not on main" in capsys.readouterr().err.lower()


def test_merge_task_rejects_when_working_tree_dirty(tmp_path, capsys):
    git = FakeGit(is_dirty=True)
    result = run(tmp_path, "feature/T1.2-test", git=git)
    assert result == 1
    assert "dirty" in capsys.readouterr().err.lower()


def test_merge_task_rejects_on_invalid_branch_name(tmp_path, capsys):
    git = FakeGit()
    result = run(tmp_path, "invalid-branch", git=git)
    assert result == 1
    assert "unknown branch" in capsys.readouterr().err.lower()


def test_merge_task_runs_gate_before_merge(tmp_path, capsys):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert any("gate" in str(c) for c in runner.calls)


def test_merge_task_rejects_on_gate_reject(tmp_path, capsys):
    git = FakeGit()
    runner = FakeRunner(gate_result=1)
    write_verdict(tmp_path, approve=False)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert result == 1
    assert "REJECT" in capsys.readouterr().out


def test_merge_task_on_approve_merges_with_no_ff(tmp_path):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert result == 0
    assert any(c[0] == "merge" and "--no-ff" in c for c in git.calls)


def test_merge_task_uses_proper_merge_message(tmp_path):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-media-header-codec", git=git, runner=runner)
    assert result == 0
    merge_calls = [c for c in git.calls if c[0] == "merge"]
    assert len(merge_calls) > 0
    msg = merge_calls[0][-1]
    assert "merge: T1.2 media header codec" in msg


def test_merge_task_deletes_branch_after_merge(tmp_path):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert result == 0
    assert any(c[0] == "branch" and c[1] == "-d" for c in git.calls)


def test_merge_task_regenerates_tasks_yaml_and_reports(tmp_path):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T0.1-test", git=git, runner=runner)
    assert result == 0
    # tasks.yaml regeneration call should happen via make plan
    assert any("plan" in str(c) for c in runner.calls)


def test_merge_task_outputs_summary_under_8_lines(tmp_path, capsys):
    git = FakeGit()
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert result == 0
    output = capsys.readouterr().out
    lines = output.strip().split('\n')
    assert len(lines) <= 8, f"Output has {len(lines)} lines, max 8: {output}"


def test_merge_task_aborts_when_gate_crashes_even_with_stale_approve(tmp_path):
    git = FakeGit()
    runner = FakeRunner(gate_result=2)
    write_verdict(tmp_path, approve=True)  # stale verdict from an earlier run
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=runner)
    assert result == 2
    assert not any(c[0] == "merge" for c in git.calls)


def test_merge_task_gates_the_branch_and_returns_to_main(tmp_path):
    events = []
    git = FakeGit()
    inner = git.__call__
    git_calls = lambda args: (events.append(("git", args)), inner(args))[1]
    runner_calls = lambda cmd: (events.append(("run", cmd)), 1)[1]
    write_verdict(tmp_path, approve=False)
    result = run(tmp_path, "feature/T1.2-test", git=git_calls, runner=runner_calls)
    assert result == 1
    assert events.index(("git", ["checkout", "feature/T1.2-test"])) < next(
        i for i, e in enumerate(events) if e[0] == "run")
    assert events[-1] == ("git", ["checkout", "main"])


def test_merge_task_aborts_merge_when_merge_fails(tmp_path):
    class FailingMerge(FakeGit):
        def __call__(self, args):
            out = super().__call__(args)
            if args[0] == "merge" and "--abort" not in args:
                raise RuntimeError("conflict")
            return out

    git = FailingMerge()
    write_verdict(tmp_path, approve=True)
    result = run(tmp_path, "feature/T1.2-test", git=git, runner=FakeRunner())
    assert result == 1
    assert ["merge", "--abort"] in git.calls


def test_merge_task_invokes_plan_sync_with_root_before_subcommand(tmp_path):
    # tools.plan takes --root as a global option, so it must precede "sync".
    runner = FakeRunner()
    write_verdict(tmp_path, approve=True)
    run(tmp_path, "feature/T1.2-test", runner=runner)
    assert ["python3", "-m", "tools.plan", "--root", str(tmp_path), "sync"] in runner.calls
