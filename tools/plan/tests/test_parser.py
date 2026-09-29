from tools.plan.parser import parse_plan

PLAN = """# Plan

## M0 — Bootstrap

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T0.1 | Repo, docs | orchestrator | — | — |
| T0.2 | crap tool | tools-engineer | M | T0.1 |
| T0.7 | gate wiring | tools-engineer | S | T0.2–T0.4 |
| T0.3 | archlint | tools-engineer | M | T0.1 |

## M1 — Wire

| id | task | agent | tier | deps |
|---|---|---|---|---|
| T1.1 | specs | spec-writer | M | M0 |
| T1.5 | reassembly (§3.1) | tv-engineer | **L** | T1.1, T0.2 |
| **CP-A** | **Emulator:** it works | emulator-tester | S | T1.5 |
"""


def tasks():
    return {t["id"]: t for t in parse_plan(PLAN)}


def test_row_fields_are_extracted():
    t = tasks()["T0.2"]
    assert (t["title"], t["agent"], t["tier"], t["deps"]) == (
        "crap tool", "tools-engineer", "M", ["T0.1"])


def test_dash_means_no_tier_and_no_deps():
    t = tasks()["T0.1"]
    assert t["tier"] is None and t["deps"] == []


def test_bold_markers_are_stripped_from_id_tier_and_title():
    assert tasks()["T1.5"]["tier"] == "L"
    assert tasks()["CP-A"]["title"] == "Emulator: it works"


def test_milestone_dep_expands_to_all_tasks_of_that_milestone():
    assert tasks()["T1.1"]["deps"] == ["T0.1", "T0.2", "T0.7", "T0.3"]


def test_range_dep_expands_numerically_over_existing_ids_only():
    assert tasks()["T0.7"]["deps"] == ["T0.2", "T0.3"]


def test_comma_list_keeps_order():
    assert tasks()["T1.5"]["deps"] == ["T1.1", "T0.2"]


def test_checkpoint_dep_stays_a_checkpoint_id():
    assert tasks()["CP-A"]["deps"] == ["T1.5"]


def test_raw_row_is_kept_for_briefs():
    assert "reassembly (§3.1)" in tasks()["T1.5"]["raw"]


def test_non_task_tables_are_ignored():
    assert parse_plan("| a | b |\n|---|---|\n| x | y |\n") == []
