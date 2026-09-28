"""Tests for tools/muterwrap summary: Muter's plain report corrected for the
mutants Muter 16 lists but never writes into the sources (recorded by
mac/scripts/muter-test.sh as "not applied").

Fixtures are the real output of `MODULE=CastDomain make mutation-mac`.
"""
import json
import subprocess
import sys
from pathlib import Path

import pytest

from tools.muterwrap.summary import summarize

FIXTURES = Path(__file__).parent / "fixtures" / "castdomain"
REPORT = (FIXTURES / "report.txt").read_text()
NOT_APPLIED = (FIXTURES / "not-applied.txt").read_text().split()
REPO_ROOT = Path(__file__).resolve().parents[3]


def outcomes_at(summary, location):
    return sorted(m["outcome"] for m in summary["mutants"] if m["location"] == location)


def test_not_applied_mutants_leave_the_score_instead_of_counting_as_survived():
    summary = summarize(REPORT, NOT_APPLIED)

    assert (summary["killed"], summary["survived"], summary["not_applied"]) == (11, 0, 5)
    assert summary["score"] == 100.0
    assert outcomes_at(summary, "TVDevice.swift:77") == ["not_applied"]


def test_a_real_survivor_stays_survived():
    summary = summarize(REPORT, [m for m in NOT_APPLIED if not m.startswith("TVDevice_77_")])

    assert (summary["killed"], summary["survived"], summary["not_applied"]) == (11, 1, 4)
    assert summary["score"] == pytest.approx(91.7, abs=0.05)
    assert outcomes_at(summary, "TVDevice.swift:77") == ["survived"]


def test_without_a_not_applied_record_the_score_matches_muter():
    summary = summarize(REPORT, [])

    assert (summary["killed"], summary["survived"], summary["not_applied"]) == (11, 5, 0)
    assert summary["score"] == pytest.approx(68.75)


def test_only_the_survived_mutant_on_a_shared_line_is_taken_out():
    # TVDevice.swift:194 has a killed RemoveSideEffects and a dropped `==`.
    summary = summarize(REPORT, NOT_APPLIED)

    assert outcomes_at(summary, "TVDevice.swift:194") == ["killed", "not_applied"]


def test_a_report_without_mutant_rows_is_rejected():
    with pytest.raises(ValueError):
        summarize("Muter finished running!\n", [])


def run_cli(*args):
    return subprocess.run([sys.executable, "-m", "tools.muterwrap", *args],
                          cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=30)


def test_cli_writes_summary_json_and_prints_the_adjusted_score(tmp_path):
    result = run_cli("--report", str(FIXTURES / "report.txt"),
                     "--not-applied", str(FIXTURES / "not-applied.txt"),
                     "--out", str(tmp_path))

    assert result.returncode == 0, result.stderr
    assert "11/11" in result.stdout
    assert "TVDevice.swift:77" in result.stdout
    written = json.loads((tmp_path / "summary.json").read_text())
    assert written["score"] == 100.0


def test_cli_treats_a_missing_not_applied_record_as_empty(tmp_path):
    result = run_cli("--report", str(FIXTURES / "report.txt"),
                     "--not-applied", str(tmp_path / "absent.txt"),
                     "--out", str(tmp_path))

    assert result.returncode == 0, result.stderr
    assert json.loads((tmp_path / "summary.json").read_text())["survived"] == 5


def test_cli_exits_2_when_the_report_is_missing(tmp_path):
    result = run_cli("--report", str(tmp_path / "absent.txt"),
                     "--not-applied", str(tmp_path / "absent.txt"),
                     "--out", str(tmp_path))

    assert result.returncode == 2
    assert "report" in result.stderr


def test_cli_exits_2_when_the_report_has_no_mutants(tmp_path):
    report = tmp_path / "report.txt"
    report.write_text("mutation-mac: BUDGET EXCEEDED after 900s, run killed\n")

    result = run_cli("--report", str(report), "--not-applied", str(tmp_path / "x"),
                     "--out", str(tmp_path))

    assert result.returncode == 2
    assert not (tmp_path / "summary.json").exists()


# Orchestrator decision: the adjusted score must never hide not-applied
# mutants silently. It warns when they are more than 20 % of all mutants or
# when one of them is not listed as manually verified in equivalent.md.
ALL_VERIFIED = "\n".join(f"| `{m}` | killed by hand |" for m in NOT_APPLIED)


def test_warns_when_not_applied_mutants_exceed_a_fifth_of_all_mutants():
    summary = summarize(REPORT, NOT_APPLIED, verified_text=ALL_VERIFIED)  # 5 of 16

    assert any("31" in w and "20%" in w for w in summary["warnings"]), summary["warnings"]


def test_warns_about_each_not_applied_mutant_nobody_verified_by_hand():
    few = NOT_APPLIED[:3]  # 3 of 16, under the 20 % share
    summary = summarize(REPORT, few, verified_text="\n".join(f"`{m}`" for m in few[:2]))

    assert len(summary["warnings"]) == 1
    assert few[2] in summary["warnings"][0]


def test_no_warning_for_a_small_share_that_was_verified_by_hand():
    few = NOT_APPLIED[:3]
    summary = summarize(REPORT, few, verified_text=ALL_VERIFIED)

    assert summary["warnings"] == []


def test_cli_prints_warnings_loudly_and_reads_equivalent_md(tmp_path):
    equivalent = tmp_path / "equivalent.md"
    equivalent.write_text("nothing verified yet\n")

    result = run_cli("--report", str(FIXTURES / "report.txt"),
                     "--not-applied", str(FIXTURES / "not-applied.txt"),
                     "--verified", str(equivalent), "--out", str(tmp_path))

    assert result.returncode == 0, result.stderr
    assert "WARNING" in result.stdout
    assert "TVDevice_77_28_2730" in result.stdout
    assert json.loads((tmp_path / "summary.json").read_text())["warnings"]
