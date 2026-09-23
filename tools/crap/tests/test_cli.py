import json
import os
import subprocess
import sys
import tempfile

from tools.crap.cli import main

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
SWIFT_FIXTURES = os.path.join(REPO_ROOT, "tools", "crap", "tests", "fixtures", "swift")
KOTLIN_FIXTURE = os.path.join(
    REPO_ROOT, "tools", "crap", "tests", "fixtures", "kotlin", "jacocoTestReport.xml"
)


def test_swift_command_writes_reports_and_exits_zero_when_under_threshold():
    with tempfile.TemporaryDirectory() as out_dir:
        exit_code = main(
            [
                "swift",
                "--package",
                SWIFT_FIXTURES,
                "--out",
                out_dir,
                "--codecov-json",
                os.path.join(SWIFT_FIXTURES, "codecov.json"),
            ]
        )
        assert exit_code == 0
        with open(os.path.join(out_dir, "crap.json"), encoding="utf-8") as handle:
            data = json.load(handle)
        assert {row["function"] for row in data} == {"addTwo", "classify", "neverCalled"}
        assert os.path.exists(os.path.join(out_dir, "crap.md"))


def test_swift_command_exits_one_when_max_is_below_every_score():
    with tempfile.TemporaryDirectory() as out_dir:
        exit_code = main(
            [
                "swift",
                "--package",
                SWIFT_FIXTURES,
                "--out",
                out_dir,
                "--codecov-json",
                os.path.join(SWIFT_FIXTURES, "codecov.json"),
                "--max",
                "0",
            ]
        )
        assert exit_code == 1


def test_swift_command_exits_two_when_package_has_no_sources_dir():
    with tempfile.TemporaryDirectory() as out_dir, tempfile.TemporaryDirectory() as empty_package:
        exit_code = main(
            ["swift", "--package", empty_package, "--out", out_dir]
        )
        assert exit_code == 2


def test_kotlin_command_writes_reports_and_exits_zero_when_under_threshold():
    with tempfile.TemporaryDirectory() as out_dir:
        exit_code = main(
            ["kotlin", "--jacoco-glob", KOTLIN_FIXTURE, "--out", out_dir]
        )
        assert exit_code == 0
        with open(os.path.join(out_dir, "crap.json"), encoding="utf-8") as handle:
            data = json.load(handle)
        assert {row["function"] for row in data} == {
            "addTwo",
            "classify",
            "neverCalled",
            "fullyCoveredNoBranch",
        }


def test_kotlin_command_exits_two_when_glob_matches_nothing():
    with tempfile.TemporaryDirectory() as out_dir:
        exit_code = main(
            ["kotlin", "--jacoco-glob", "no/such/*.xml", "--out", out_dir]
        )
        assert exit_code == 2


def test_allowlisted_violation_is_reported_but_does_not_fail():
    with tempfile.TemporaryDirectory() as out_dir:
        allowlist_path = os.path.join(out_dir, "allowlist.toml")
        with open(allowlist_path, "w", encoding="utf-8") as handle:
            handle.write(
                '[[allow]]\n'
                'file = "*"\n'
                'function = "*"\n'
                'reason = "everything, for this test"\n'
            )
        exit_code = main(
            [
                "swift",
                "--package",
                SWIFT_FIXTURES,
                "--out",
                out_dir,
                "--codecov-json",
                os.path.join(SWIFT_FIXTURES, "codecov.json"),
                "--max",
                "0",
                "--allowlist",
                allowlist_path,
            ]
        )
        assert exit_code == 0
        with open(os.path.join(out_dir, "crap.json"), encoding="utf-8") as handle:
            data = json.load(handle)
        assert all(row["allowlisted"] for row in data)


def test_changed_since_narrows_the_gate_to_touched_functions():
    with tempfile.TemporaryDirectory() as repo:
        run = lambda *args: subprocess.run(args, cwd=repo, check=True, capture_output=True)
        run("git", "init", "-q")
        run("git", "config", "user.email", "t@example.com")
        run("git", "config", "user.name", "T")
        sources = os.path.join(repo, "Sources")
        os.makedirs(sources)
        source_path = os.path.join(sources, "Foo.swift")
        with open(source_path, "w", encoding="utf-8") as handle:
            handle.write("public func addTwo(_ a: Int, _ b: Int) -> Int {\n    return a + b\n}\n")
        run("git", "add", ".")
        run("git", "commit", "-q", "-m", "initial")

        out_dir = os.path.join(repo, "out")
        exit_code = main(
            [
                "swift",
                "--package",
                repo,
                "--out",
                out_dir,
                "--codecov-json",
                os.path.join(SWIFT_FIXTURES, "codecov.json"),
                "--max",
                "100",
                "--max-changed",
                "0",
                "--changed-since",
                "HEAD",
            ]
        )
        # Nothing changed since HEAD (no working-tree diff), so the
        # changed-only threshold never applies and the run stays green.
        assert exit_code == 0


def test_cli_runs_as_a_module_and_exits_two_on_bad_usage():
    result = subprocess.run(
        [sys.executable, "-m", "tools.crap"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
