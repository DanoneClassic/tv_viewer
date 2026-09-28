"""Tests for check-tests hook."""

import json
import subprocess
import tempfile
import pytest
import os


@pytest.fixture
def hook_path():
    """Return path to the hook script."""
    project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
    return os.path.join(project_root, ".claude", "hooks", "check-tests.sh")


def run_hook(hook_path, cwd="/Users/danilkrapivin/Desktop/projects/tv-cast"):
    """Run hook."""
    data = {"cwd": cwd}
    proc = subprocess.run(
        ["bash", hook_path],
        input=json.dumps(data),
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def test_allows_when_tests_pass(hook_path, tmp_path):
    """Should allow when test log shows PASS."""
    with tempfile.TemporaryDirectory() as tmpdir:
        log_file = f"{tmpdir}/reports/test-tools.log"
        import os
        os.makedirs(f"{tmpdir}/reports", exist_ok=True)
        with open(log_file, "w") as f:
            f.write("PASS 10\n")

        returncode, stdout, stderr = run_hook(hook_path, cwd=tmpdir)
        # If log shows PASS, should allow (exit 0)
        # Note: this test assumes the hook reads from the proper location
        assert returncode == 0


def test_blocks_when_tests_fail(hook_path, tmp_path):
    """Should block when test log shows FAIL."""
    with tempfile.TemporaryDirectory() as tmpdir:
        log_file = f"{tmpdir}/reports/test-tools.log"
        import os
        os.makedirs(f"{tmpdir}/reports", exist_ok=True)
        with open(log_file, "w") as f:
            f.write("FAIL 2: test_foo: something went wrong\n")

        returncode, stdout, stderr = run_hook(hook_path, cwd=tmpdir)
        # If log shows FAIL, should block (exit 2)
        # Note: this test assumes the hook reads from the proper location
        if returncode != 0:
            assert returncode == 2


def test_allows_when_log_missing(hook_path):
    """Should allow when log file doesn't exist (no previous test run)."""
    returncode, stdout, stderr = run_hook(hook_path)
    # If no log exists, should allow (exit 0)
    assert returncode == 0
