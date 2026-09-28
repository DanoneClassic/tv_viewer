"""End-to-end regression for T0.8: run the REAL Muter with our test-runner
script on a tiny real SwiftPM package with swift-testing tests.

Muter 16 builds all mutants into one copy (mutation schemata) and selects
one per run through an environment variable, so after the first build every
mutant reuses the warm build. These tests prove that reuse is sound: every
mutant the tests kill is reported killed, and the one they miss is reported
survived (not hidden as killed or as a build error).
"""
import re
import shutil
import subprocess
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
FIXTURE = Path(__file__).parent / "fixtures" / "tinypkg"
MUTER = "/opt/homebrew/bin/muter"


@pytest.fixture(scope="module")
def muter_results(tmp_path_factory):
    # Muter mutates a sibling copy of the cwd, so give it a private parent.
    pkg = tmp_path_factory.mktemp("muter") / "pkg"
    shutil.copytree(FIXTURE, pkg)
    shutil.copytree(REPO_ROOT / "mac" / "scripts", pkg / "scripts")

    result = subprocess.run(
        [MUTER, "run", "--skip-update-check", "--skip-coverage", "--format", "plain",
         "--files-to-mutate", "Sources/Tiny/Tiny.swift",
         "--files-to-mutate", "Sources/Tiny/Weak.swift"],
        cwd=str(pkg), capture_output=True, text=True, timeout=600,
    )
    rows = dict(re.findall(r"^(\w+\.swift:\d+)\s+\w+\s+(mutant \w+.*?)\s*$",
                           result.stdout, re.MULTILINE))
    return rows, result.stdout


def test_every_mutant_the_tests_kill_is_reported_killed(muter_results):
    rows, out = muter_results
    assert rows.get("Tiny.swift:2", "").startswith("mutant killed"), out
    assert rows.get("Tiny.swift:6", "").startswith("mutant killed"), out


def test_a_mutant_the_tests_miss_is_reported_survived(muter_results):
    rows, out = muter_results
    assert rows.get("Weak.swift:3") == "mutant survived", out
