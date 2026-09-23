import json
import os
import tempfile

from tools.crap.allowlist import Allowlist, AllowlistEntry
from tools.crap.model import FunctionMetric
from tools.crap.report import evaluate, has_violations, write_json, write_md


def _metric(file="a.swift", function="f", start=1, end=1, comp=5, cov=0.0):
    return FunctionMetric(file=file, function=function, start_line=start, end_line=end, comp=comp, cov=cov)


def test_evaluate_computes_crap_score_per_function():
    rows = evaluate([_metric(comp=5, cov=0.0)], allowlist=Allowlist.empty(), max_score=30, max_changed=15, changed_lines={})
    assert rows[0].crap == 30.0


def test_evaluate_flags_violation_over_the_default_threshold():
    rows = evaluate([_metric(comp=10, cov=0.0)], allowlist=Allowlist.empty(), max_score=30, max_changed=15, changed_lines={})
    assert rows[0].crap == 110.0
    assert rows[0].violates is True


def test_evaluate_passes_exactly_at_the_threshold():
    # comp=5,cov=0 -> 30.0 exactly; nudging cov down a hair pushes over 30.
    rows = evaluate([_metric(comp=5, cov=0.0)], allowlist=Allowlist.empty(), max_score=30, max_changed=15, changed_lines={})
    assert rows[0].violates is False


def test_evaluate_uses_changed_threshold_for_functions_touched_since_ref():
    metric = _metric(file="a.swift", start=1, end=5, comp=6, cov=0.0)  # crap = 42
    changed = {"a.swift": {3}}
    rows = evaluate([metric], allowlist=Allowlist.empty(), max_score=100, max_changed=15, changed_lines=changed)
    assert rows[0].changed is True
    assert rows[0].violates is True  # 42 > max_changed(15), even though under max_score(100)


def test_evaluate_does_not_apply_changed_threshold_to_untouched_functions():
    metric = _metric(file="a.swift", start=1, end=5, comp=6, cov=0.0)  # crap = 42
    changed = {"a.swift": {50}}  # outside the function span
    rows = evaluate([metric], allowlist=Allowlist.empty(), max_score=100, max_changed=15, changed_lines=changed)
    assert rows[0].changed is False
    assert rows[0].violates is False  # judged against max_score(100), not max_changed


def test_evaluate_marks_allowlisted_functions_but_they_never_violate():
    allowlist = Allowlist([AllowlistEntry(file="a.swift", function="f", reason="known issue")])
    rows = evaluate([_metric(comp=20, cov=0.0)], allowlist=allowlist, max_score=30, max_changed=15, changed_lines={})
    assert rows[0].allowlisted is True
    assert rows[0].violates is False


def test_has_violations_true_when_any_row_violates():
    allowlist = Allowlist.empty()
    rows = evaluate([_metric(comp=10, cov=0.0)], allowlist=allowlist, max_score=30, max_changed=15, changed_lines={})
    assert has_violations(rows) is True


def test_write_json_and_md_produce_sorted_reports():
    rows = evaluate(
        [_metric(function="low", comp=1, cov=1.0), _metric(function="high", comp=10, cov=0.0)],
        allowlist=Allowlist.empty(),
        max_score=30,
        max_changed=15,
        changed_lines={},
    )
    with tempfile.TemporaryDirectory() as out_dir:
        write_json(rows, os.path.join(out_dir, "crap.json"))
        write_md(rows, os.path.join(out_dir, "crap.md"), max_score=30, max_changed=15)

        with open(os.path.join(out_dir, "crap.json"), encoding="utf-8") as handle:
            data = json.load(handle)
        assert [d["function"] for d in data] == ["high", "low"]
        assert data[0]["crap"] == 110.0

        with open(os.path.join(out_dir, "crap.md"), encoding="utf-8") as handle:
            md = handle.read()
        assert "## Violations" in md
        assert "| high |" in md
        assert md.index("| high |") < md.index("| low |")
