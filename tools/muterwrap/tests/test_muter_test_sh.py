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


class TestForceRecompile:
    def test_advances_mtimes_of_source_files_strictly_past_a_reference_time(self, tmp_path):
        (tmp_path / "Sources").mkdir()
        (tmp_path / "Tests").mkdir()
        source_file = tmp_path / "Sources" / "Thing.swift"
        test_file = tmp_path / "Tests" / "ThingTests.swift"
        source_file.write_text("// original\n")
        test_file.write_text("// original\n")

        # Simulate the exact bug: the mutated file is written and the
        # rebuild is kicked off within the same wall-clock second as a
        # previous build's mtime record.
        reference_epoch = time.time()

        result = run_bash(f'cd "{tmp_path}" && force_recompile "Sources Tests"')
        assert result.returncode == 0, result.stderr

        assert source_file.stat().st_mtime > reference_epoch + 1
        assert test_file.stat().st_mtime > reference_epoch + 1

    def test_only_touches_recognised_source_extensions(self, tmp_path):
        (tmp_path / "Sources").mkdir()
        readme = tmp_path / "Sources" / "README.md"
        readme.write_text("notes\n")
        old_mtime = time.time() - 3600
        os.utime(readme, (old_mtime, old_mtime))

        result = run_bash(f'cd "{tmp_path}" && force_recompile "Sources"')
        assert result.returncode == 0, result.stderr

        assert readme.stat().st_mtime == pytest.approx(old_mtime, abs=1)
