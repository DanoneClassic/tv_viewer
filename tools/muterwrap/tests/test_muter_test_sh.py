"""Regression tests for mac/scripts/muter-test.sh.

muter-test.sh is Muter's test-runner executable (see mac/muter.conf.yml).
It is bash, not Python, so these tests drive it through subprocess: they
`source` the script with MUTER_TEST_SCRIPT_SOURCED=1 (which suppresses
its `main`) and then call its functions directly, so the slow, real
`swift test` never runs in this suite.
"""
import os
import subprocess
import time
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
SCRIPT = REPO_ROOT / "mac" / "scripts" / "muter-test.sh"


def run_bash(snippet: str, timeout: float = 20) -> subprocess.CompletedProcess:
    """Sources muter-test.sh, then runs `snippet` (bash code) in the same shell."""
    full = f'source "{SCRIPT}"\n{snippet}\n'
    return subprocess.run(
        ["bash", "-c", full],
        env={**os.environ, "MUTER_TEST_SCRIPT_SOURCED": "1"},
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def test_script_exists_and_is_executable():
    assert SCRIPT.is_file()
    assert os.access(SCRIPT, os.X_OK)


class TestRunWithTimeout:
    def test_kills_a_hanging_child_and_returns_non_zero_within_budget(self):
        start = time.monotonic()
        result = run_bash(
            'if run_with_timeout 1 sleep 30; then s=0; else s=$?; fi; echo "exit=$s"'
        )
        elapsed = time.monotonic() - start

        # The watchdog fires at 1s, waits a grace period, then SIGKILLs --
        # well within the 30s the hanging `sleep` would otherwise take.
        assert elapsed < 10, f"took {elapsed:.1f}s, should be killed well under the 30s hang"
        assert "exit=0" not in result.stdout, result.stdout
        assert "exit=" in result.stdout, result.stdout
        assert "TIMEOUT" in result.stderr

    def test_kills_the_whole_process_tree_not_just_the_top_process(self):
        # A subshell that itself backgrounds a sleep -- if only the
        # top-level process were killed, this grandchild would keep
        # running (and keep the test flaky/hanging) after we return.
        result = run_bash(
            'run_with_timeout 1 bash -c "sleep 30 & wait"; '
            'sleep 6; '
            'pgrep -f "sleep 30" >/tmp/muter_test_leftover_$$.txt 2>&1; '
            'cat /tmp/muter_test_leftover_$$.txt; rm -f /tmp/muter_test_leftover_$$.txt'
        )
        assert result.stdout.strip() == "", f"leaked process(es): {result.stdout!r}"

    def test_returns_the_command_exit_status_when_it_finishes_in_time(self):
        # muter-test.sh runs under `set -e`, which we inherit via `source`,
        # so capture the status with an if/else rather than a bare `; $?`.
        result = run_bash(
            'if run_with_timeout 5 bash -c "exit 3"; then s=0; else s=$?; fi; echo "exit=$s"'
        )
        assert "exit=3" in result.stdout, result.stdout

    def test_does_not_wait_out_the_full_timeout_when_command_finishes_quickly(self):
        start = time.monotonic()
        result = run_bash('run_with_timeout 30 true; echo "exit=$?"')
        elapsed = time.monotonic() - start
        assert "exit=0" in result.stdout, result.stdout
        assert elapsed < 10, f"took {elapsed:.1f}s for an instant command"

    def test_never_leaves_the_watchdog_sleep_holding_stdout_across_many_instant_commands(self):
        # The parent kills the watchdog right after an instant command; if
        # that lands before the watchdog's sleep is tracked, the sleep is
        # orphaned and holds the pipe. Repeating makes that race certain.
        start = time.monotonic()
        result = run_bash(
            'for i in $(seq 1 40); do run_with_timeout 30 true; done; echo "done"'
        )
        elapsed = time.monotonic() - start
        assert "done" in result.stdout, result.stdout
        assert elapsed < 10, f"took {elapsed:.1f}s, an orphaned sleep held the pipe"


def run_main(cwd: Path, env_overrides: dict, timeout: float = 30) -> subprocess.CompletedProcess:
    """Runs muter-test.sh the way Muter does: as an executable, cwd = the copy."""
    return subprocess.run(
        [str(SCRIPT)],
        env={**os.environ, **env_overrides},
        cwd=str(cwd),
        capture_output=True,
        text=True,
        timeout=timeout,
    )


class TestMutantRun:
    # Muter 16 inserts ALL mutants at once (mutation schemata) and picks the
    # active one per run through an environment variable, so the sources in
    # mac_mutated never change between runs. Touching them forced a full
    # rebuild of every target for every mutant (~2 min each on mac/), which
    # blew the whole mutation budget before a single mutant was reported.

    def test_leaves_source_mtimes_alone_so_the_warm_build_is_reused(self, tmp_path):
        (tmp_path / "Sources").mkdir()
        source_file = tmp_path / "Sources" / "Thing.swift"
        source_file.write_text("// schemata\n")
        old_mtime = time.time() - 3600
        os.utime(source_file, (old_mtime, old_mtime))

        result = run_main(tmp_path, {"MUTER_TEST_BUILD_COMMAND": "true",
                                     "MUTER_TEST_COMMAND": "true"})

        assert result.returncode == 0, result.stderr
        assert source_file.stat().st_mtime == pytest.approx(old_mtime, abs=1)

    def test_the_cold_build_may_outlast_the_per_mutant_test_timeout(self, tmp_path):
        # The first (baseline) call compiles every target from scratch; that
        # must not be cut off by the timeout meant for a hanging mutant.
        result = run_main(tmp_path, {"MUTER_TEST_BUILD_COMMAND": "sleep 3",
                                     "MUTER_TEST_BUILD_TIMEOUT": "20",
                                     "MUTER_TEST_TIMEOUT": "1",
                                     "MUTER_TEST_COMMAND": "true"})

        assert result.returncode == 0, result.stderr

    def test_a_hanging_mutant_is_cut_off_by_the_test_timeout(self, tmp_path):
        start = time.monotonic()
        result = run_main(tmp_path, {"MUTER_TEST_BUILD_COMMAND": "true",
                                     "MUTER_TEST_TIMEOUT": "1",
                                     "MUTER_TEST_COMMAND": "sleep 30"})
        elapsed = time.monotonic() - start

        assert result.returncode != 0
        assert elapsed < 10, f"took {elapsed:.1f}s, the hanging test should be killed"

    def test_tests_do_not_run_when_the_build_fails(self, tmp_path):
        result = run_main(tmp_path, {"MUTER_TEST_BUILD_COMMAND": "false",
                                     "MUTER_TEST_COMMAND": "touch tests-ran"})

        assert result.returncode != 0
        assert not (tmp_path / "tests-ran").exists()

    def test_a_mutant_missing_from_the_sources_is_recorded_as_not_applied(self, tmp_path):
        # Muter 16 lists some mutants (e.g. a comparison inside a closure
        # whose statement also has a RemoveSideEffects mutant) but never
        # writes their schema. Testing them would test unmutated code and
        # report a false "survived". Exit 0 on purpose: a non-zero exit
        # without a test failure reads as a build error, and five in a row
        # make Muter abort the whole run.
        (tmp_path / "Sources").mkdir()
        (tmp_path / "Sources" / "Thing.swift").write_text(
            'if ProcessInfo.processInfo.environment["Thing_3_5_40"] != nil {}\n')
        record = tmp_path / "not-applied.txt"

        result = run_main(tmp_path, {"Thing_3_9_42": "YES",
                                     "MUTER_TEST_NOT_APPLIED_FILE": str(record),
                                     "MUTER_TEST_BUILD_COMMAND": "touch built",
                                     "MUTER_TEST_COMMAND": "touch tested"})

        assert result.returncode == 0, result.stderr
        assert record.read_text().split() == ["Thing_3_9_42"]
        assert "Thing_3_9_42" in result.stdout
        assert not (tmp_path / "built").exists()
        assert not (tmp_path / "tested").exists()

    def test_a_mutant_present_in_the_sources_is_built_and_tested(self, tmp_path):
        (tmp_path / "Sources").mkdir()
        (tmp_path / "Sources" / "Thing.swift").write_text(
            'if ProcessInfo.processInfo.environment["Thing_3_9_42"] != nil {}\n')
        record = tmp_path / "not-applied.txt"

        result = run_main(tmp_path, {"Thing_3_9_42": "YES",
                                     "MUTER_TEST_NOT_APPLIED_FILE": str(record),
                                     "MUTER_TEST_BUILD_COMMAND": "touch built",
                                     "MUTER_TEST_COMMAND": "touch tested"})

        assert result.returncode == 0, result.stderr
        assert not record.exists()
        assert (tmp_path / "tested").exists()

    def test_the_baseline_run_without_a_mutant_is_built_and_tested(self, tmp_path):
        (tmp_path / "Sources").mkdir()
        record = tmp_path / "not-applied.txt"

        result = run_main(tmp_path, {"MUTER_TEST_NOT_APPLIED_FILE": str(record),
                                     "MUTER_TEST_BUILD_COMMAND": "touch built",
                                     "MUTER_TEST_COMMAND": "touch tested"})

        assert result.returncode == 0, result.stderr
        assert not record.exists()
        assert (tmp_path / "tested").exists()

    def test_reports_a_failing_test_run_as_non_zero(self, tmp_path):
        result = run_main(tmp_path, {"MUTER_TEST_BUILD_COMMAND": "true",
                                     "MUTER_TEST_COMMAND": "false"})

        assert result.returncode != 0
