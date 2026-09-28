"""End-to-end regression for T0.8: run the REAL Muter with our test-runner
script on a tiny real SwiftPM package with swift-testing tests.

Muter 16 builds all mutants into one copy (mutation schemata) and selects
one per run through an environment variable, so after the first build every
mutant reuses the warm build. These tests prove that reuse is sound: every
mutant the tests kill is reported killed, and the one they miss is reported
survived (not hidden as killed or as a build error). Mutants that Muter
lists but never writes into the sources are recorded as not applied.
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
         "--files-to-mutate", "Sources/Tiny/Weak.swift",
         "--files-to-mutate", "Sources/Tiny/Bag.swift"],
        cwd=str(pkg), capture_output=True, text=True, timeout=600,
    )
    rows = dict(re.findall(r"^(\w+\.swift:\d+)\s+\w+\s+(mutant \w+.*?)\s*$",
                           result.stdout, re.MULTILINE))
    not_applied_file = pkg.parent / "reports" / "mutation" / "mac" / "not-applied.txt"
    not_applied = not_applied_file.read_text().split() if not_applied_file.exists() else []
    return rows, result.stdout, not_applied


def test_every_mutant_the_tests_kill_is_reported_killed(muter_results):
    rows, out, _ = muter_results
    assert rows.get("Tiny.swift:2", "").startswith("mutant killed"), out
    assert rows.get("Tiny.swift:6", "").startswith("mutant killed"), out


def test_a_mutant_the_tests_miss_is_reported_survived(muter_results):
    rows, out, _ = muter_results
    assert rows.get("Weak.swift:3") == "mutant survived", out


def test_a_mutant_muter_drops_from_the_schemata_is_recorded_as_not_applied(muter_results):
    # Muter 16 lists the `==` mutant in the closure on Bag.swift:11 but never
    # writes its schema, so its run tests unmutated code and "survives".
    _, out, not_applied = muter_results
    assert [m for m in not_applied if m.startswith("Bag_11_")], (not_applied, out)


def test_mutants_muter_applied_are_not_recorded_as_not_applied(muter_results):
    _, out, not_applied = muter_results
    assert not [m for m in not_applied if m.startswith(("Tiny_", "Weak_"))], not_applied
