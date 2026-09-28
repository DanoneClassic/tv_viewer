"""End-to-end regression for T0.8: run the REAL Muter with our test-runner
script on a tiny real SwiftPM package whose tests kill every mutant.

Before the fix, Muter's stale incremental build made killed mutants show up
as "survived"; a 100 % score here proves each mutant is rebuilt and tested.
"""
import shutil
import subprocess
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
FIXTURE = Path(__file__).parent / "fixtures" / "tinypkg"
MUTER = "/opt/homebrew/bin/muter"


def test_known_killed_mutants_are_reported_killed_not_survived(tmp_path):
    # Muter mutates a sibling copy of the cwd, so give it a private parent.
    pkg = tmp_path / "pkg"
    shutil.copytree(FIXTURE, pkg)
    scripts = pkg / "scripts"
    shutil.copytree(REPO_ROOT / "mac" / "scripts", scripts)

    result = subprocess.run(
        [MUTER, "run", "--skip-update-check", "--format", "plain",
         "--files-to-mutate", "Sources/Tiny/Tiny.swift"],
        cwd=str(pkg), capture_output=True, text=True, timeout=600,
    )

    out = result.stdout
    assert "mutant killed" in out, out
    assert "mutant survived" not in out, out
    assert "Mutation Score of Test Suite: 100%" in out, out
