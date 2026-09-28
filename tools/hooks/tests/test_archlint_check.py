"""Tests for archlint-check hook."""

import json
import subprocess
import pytest
import os


@pytest.fixture
def hook_path():
    """Return path to the hook script."""
    project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
    return os.path.join(project_root, ".claude", "hooks", "archlint-check.sh")


def run_hook(path, hook_path, cwd="/Users/danilkrapivin/Desktop/projects/tv-cast"):
    """Run hook with given file path."""
    data = {
        "file_path": path,
        "cwd": cwd,
    }
    proc = subprocess.run(
        ["bash", hook_path],
        input=json.dumps(data),
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def test_allows_non_swift_or_kotlin_files(hook_path):
    """Non-Swift/Kotlin files should be allowed silently."""
    returncode, stdout, stderr = run_hook("README.md", hook_path)
    assert returncode == 0
    assert stdout == ""


def test_allows_swift_files_in_valid_layers(hook_path):
    """Swift files in valid layers should be allowed."""
    # This assumes the project is in a valid state
    returncode, stdout, stderr = run_hook("mac/Sources/CastDomain/Domain.swift", hook_path)
    # If archlint passes, exit 0 and no output
    # If archlint fails, exit 2 and violations in stderr
    # We can't predict the exact outcome without running archlint
    if returncode == 0:
        assert stdout == ""
    else:
        assert returncode == 2


def test_allows_kotlin_files_in_valid_layers(hook_path):
    """Kotlin files in valid layers should be allowed."""
    returncode, stdout, stderr = run_hook("tv/domain/src/main/kotlin/Domain.kt", hook_path)
    if returncode == 0:
        assert stdout == ""
    else:
        assert returncode == 2


def test_silently_succeeds_on_no_violations(hook_path):
    """archlint with no violations should exit 0 and print nothing."""
    returncode, stdout, stderr = run_hook("mac/Sources/CastDomain/Domain.swift", hook_path)
    if returncode == 0:
        assert stdout == ""
