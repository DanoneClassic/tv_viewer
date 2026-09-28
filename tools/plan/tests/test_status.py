from tools.plan.status import apply_status, merged_ids, model_for, next_ready


def task(tid, deps=(), tier="M", agent="tv-engineer"):
    return {"id": tid, "title": tid, "agent": agent, "tier": tier,
            "deps": list(deps), "status": "todo"}


def test_merged_ids_reads_leading_task_ids_of_merge_subjects():
    subjects = ["merge: T1.2 mac protocol codecs", "merge: T2.5 tv domain"]
    assert merged_ids(subjects) == {"T1.2", "T2.5"}


def test_merged_ids_ignores_ids_mentioned_later_in_the_subject():
    assert merged_ids(["merge: docs token tasks T0.10-T0.15"]) == set()


def test_merged_ids_ignores_non_merge_subjects_and_tolerates_none():
    assert merged_ids(["feat(x): T1.1 thing", "Merge remote-tracking branch"]) == set()
    assert merged_ids([]) == set()


def test_merged_ids_reads_combined_merges():
    assert merged_ids(["merge: T3.1, T3.2 adapters"]) == {"T3.1", "T3.2"}


def test_apply_status_marks_merged_tasks_and_checkpoint_tags_done():
    tasks = [task("T1.1"), task("T1.2"), task("CP-A")]
    out = apply_status(tasks, {"T1.1"}, {"cp-A"})
    assert [t["status"] for t in out] == ["done", "todo", "done"]


def test_apply_status_does_not_mutate_input():
    tasks = [task("T1.1")]
    apply_status(tasks, {"T1.1"}, set())
    assert tasks[0]["status"] == "todo"


def test_next_ready_returns_first_todo_task_whose_deps_are_done():
    tasks = apply_status([task("A"), task("B", ["A"]), task("C", ["B"])], {"A"}, set())
    assert next_ready(tasks)["id"] == "B"


def test_next_ready_skips_blocked_and_done_tasks():
    tasks = apply_status([task("A"), task("B", ["A"]), task("C")], {"C"}, set())
    assert next_ready(tasks)["id"] == "A"


def test_next_ready_is_none_when_everything_is_done_or_blocked():
    tasks = apply_status([task("A", ["Z"])], set(), set())
    assert next_ready(tasks) is None


def test_next_ready_treats_unknown_deps_as_not_done():
    assert next_ready([task("A", ["ghost"])]) is None


def test_model_for_tier_follows_routing_table():
    assert [model_for(t) for t in ("S", "M", "L", None)] == [
        "haiku", "sonnet", "opus", "-"]


def test_next_ready_skips_orchestrator_tasks_which_are_not_dispatchable():
    tasks = [task("A", agent="orchestrator"), task("B")]
    assert next_ready(tasks)["id"] == "B"


REAL_SUBJECTS = [
    "merge: T1.2 mac protocol codecs",
    "merge: T3.2 tv TcpControlServer/ControlConnection",
    "Merge T1.7: receiver session spec follow-ups + step glue",
    "Merge T2.4: receiver session, pairing, keepalive (tv domain)",
    "Merge T0.6: Swift test support (ExamplesTable, GoldenVectors) and Muter config",
    "Merge ADR-005",
    "Merge docs/plan-followups",
    "merge: docs token-efficiency tasks T0.10-T0.15",
    "Merge branch 'main' into feature/T0.13-tasks-yaml-briefs",
    "Merge remote-tracking branch 'origin/main' into feature/T3.2-tv-tcp-control-server",
]


def test_merged_ids_understands_real_history_subject_shapes():
    assert merged_ids(REAL_SUBJECTS) == {"T1.2", "T3.2", "T1.7", "T2.4", "T0.6"}


def test_backfill_marks_tasks_done_without_merge_subjects():
    out = apply_status([task("T0.1"), task("T0.7")], set(), set(), backfill={"T0.1"})
    assert [t["status"] for t in out] == ["done", "todo"]


def test_backfill_unlocks_dependents():
    tasks = apply_status([task("T0.1"), task("T0.2", ["T0.1"])],
                         set(), set(), backfill={"T0.1"})
    assert next_ready(tasks)["id"] == "T0.2"


def test_next_ready_never_returns_task_with_undone_dependency():
    import itertools
    graph = [task("A"), task("B", ["A"]), task("C", ["B"]), task("D", ["A", "C"])]
    ids = [t["id"] for t in graph]
    for size in range(len(ids) + 1):
        for done in itertools.combinations(ids, size):  # includes out-of-order merges
            picked = next_ready(apply_status(graph, set(done), set()))
            if picked:
                assert picked["id"] not in done
                assert set(picked["deps"]) <= set(done)
