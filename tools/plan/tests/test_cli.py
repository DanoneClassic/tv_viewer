import json
import os

from tools.plan.cli import main

PLAN = """## M0 — Boot

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T0.1 | first | tools-engineer | S | — |
| T0.2 | second §1 | tv-engineer | **L** | T0.1 |
"""
PROTOCOL = "# P\n\n## 1. Discovery\n\ndiscovery body\n"


def git(subjects=(), tags=()):
    def run(args):
        return list(subjects) if args[0] == "log" else list(tags)
    return run


def make_repo(tmp_path):
    (tmp_path / "docs").mkdir()
    (tmp_path / "docs" / "plan.md").write_text(PLAN, encoding="utf-8")
    (tmp_path / "docs" / "protocol.md").write_text(PROTOCOL, encoding="utf-8")
    return str(tmp_path)


def run(root, *argv, subjects=()):
    return main(["--root", root, *argv], git=git(subjects))


def load(root):
    with open(os.path.join(root, "docs", "tasks.yaml"), encoding="utf-8") as f:
        return json.load(f)["tasks"]


def test_sync_writes_tasks_yaml_with_status_from_merges(tmp_path):
    root = make_repo(tmp_path)
    assert run(root, "sync", subjects=["merge: T0.1 first"]) == 0
    tasks = load(root)
    assert [(t["id"], t["status"]) for t in tasks] == [("T0.1", "done"), ("T0.2", "todo")]
    assert "raw" not in tasks[0]


def test_check_passes_after_sync_even_when_status_changes(tmp_path):
    root = make_repo(tmp_path)
    run(root, "sync")
    assert run(root, "check", subjects=["merge: T0.1 first"]) == 0


def test_check_fails_when_plan_changed_after_sync(tmp_path):
    root = make_repo(tmp_path)
    run(root, "sync")
    plan = tmp_path / "docs" / "plan.md"
    plan.write_text(PLAN.replace("second", "renamed"), encoding="utf-8")
    assert run(root, "check") == 1


def test_check_fails_when_tasks_yaml_is_missing(tmp_path):
    assert run(make_repo(tmp_path), "check") == 1


def test_check_fails_when_plan_gained_a_row_missing_from_tasks_yaml(tmp_path):
    root = make_repo(tmp_path)
    run(root, "sync")
    plan = tmp_path / "docs" / "plan.md"
    plan.write_text(PLAN + "| T0.3 | third | tv-engineer | M | T0.2 |\n", encoding="utf-8")
    assert run(root, "check") == 1


def test_sync_reads_backfill_from_docs_done_txt(tmp_path):
    root = make_repo(tmp_path)
    (tmp_path / "docs" / "done.txt").write_text("# no merge subject\nT0.1\n\n", encoding="utf-8")
    run(root, "sync")
    assert [t["status"] for t in load(root)] == ["done", "todo"]


def test_missing_plan_is_a_usage_error(tmp_path):
    assert run(str(tmp_path), "sync") == 2


def test_next_prints_id_agent_tier_model(tmp_path, capsys):
    root = make_repo(tmp_path)
    assert run(root, "next", subjects=["merge: T0.1 first"]) == 0
    assert capsys.readouterr().out.split() == ["T0.2", "tv-engineer", "L", "opus"]


def test_next_reports_nothing_ready(tmp_path, capsys):
    root = make_repo(tmp_path)
    assert run(root, "next", subjects=["merge: T0.1 x", "merge: T0.2 y"]) == 0
    assert "no ready task" in capsys.readouterr().out


def test_brief_writes_file_under_agents_briefs(tmp_path):
    root = make_repo(tmp_path)
    assert run(root, "brief", "T0.2") == 0
    text = (tmp_path / ".agents" / "briefs" / "T0.2.md").read_text(encoding="utf-8")
    assert "second §1" in text and "discovery body" in text


def test_brief_for_unknown_id_is_a_usage_error(tmp_path):
    assert run(make_repo(tmp_path), "brief", "T9.9") == 2
