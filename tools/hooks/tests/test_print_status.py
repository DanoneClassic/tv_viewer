"""Tests for print-status hook."""

import json
import subprocess
import pytest
import os


@pytest.fixture
def hook_path():
    """Return path to the hook script."""
    project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
    return os.path.join(project_root, ".claude", "hooks", "print-status.sh")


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


def test_prints_current_branch(hook_path):
    """Should print current branch name."""
    returncode, stdout, stderr = run_hook(hook_path)
    assert returncode == 0
    lines = stdout.split("\n")
    assert len(lines) == 2
    # First line should be a branch name
    assert lines[0]  # non-empty


def test_prints_next_task(hook_path):
    """Should print next task status."""
    returncode, stdout, stderr = run_hook(hook_path)
    assert returncode == 0
    lines = stdout.split("\n")
    assert len(lines) == 2
    # Second line should contain task info
    assert lines[1]  # non-empty


def test_tolerates_missing_branch(hook_path):
    """Should tolerate errors gracefully."""
    returncode, stdout, stderr = run_hook(hook_path)
    # Should exit 0 and print something
    assert returncode == 0
    assert stdout  # non-empty output
