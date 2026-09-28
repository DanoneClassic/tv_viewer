"""Tests for block-bypass-flags hook."""

import json
import subprocess
import pytest
import os


@pytest.fixture
def hook_path():
    """Return path to the hook script."""
    project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
    return os.path.join(project_root, ".claude", "hooks", "block-bypass-flags.sh")


def run_hook(cmd, hook_path, cwd="."):
    """Run hook with given command."""
    data = {"tool_input": {"command": cmd}, "cwd": cwd}
    proc = subprocess.run(
        ["bash", hook_path],
        input=json.dumps(data),
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def test_allows_normal_git_commit(hook_path):
    """Normal git commit without flags should be allowed."""
    returncode, stdout, stderr = run_hook("git commit -m 'test'", hook_path)
    assert returncode == 0


def test_blocks_commit_with_no_verify(hook_path):
    """git commit --no-verify should be blocked."""
    returncode, stdout, stderr = run_hook("git commit --no-verify -m 'test'", hook_path)
    assert returncode == 2
    assert "no-verify" in stderr.lower()


def test_blocks_commit_with_n_flag(hook_path):
    """git commit -n should be blocked."""
    returncode, stdout, stderr = run_hook("git commit -n -m 'test'", hook_path)
    assert returncode == 2
    assert "-n" in stderr or "bypass" in stderr.lower()


def test_blocks_commit_with_no_gpg_sign(hook_path):
    """git commit --no-gpg-sign should be blocked."""
    returncode, stdout, stderr = run_hook("git commit --no-gpg-sign -m 'test'", hook_path)
    assert returncode == 2
    assert "gpg" in stderr.lower()


def test_allows_normal_git_push(hook_path):
    """Normal git push should be allowed."""
    returncode, stdout, stderr = run_hook("git push origin main", hook_path)
    assert returncode == 0


def test_blocks_push_with_no_verify(hook_path):
    """git push --no-verify should be blocked."""
    returncode, stdout, stderr = run_hook("git push --no-verify origin main", hook_path)
    assert returncode == 2
    assert "no-verify" in stderr.lower()


def test_blocks_push_with_no_gpg_sign(hook_path):
    """git push --no-gpg-sign should be blocked."""
    returncode, stdout, stderr = run_hook("git push --no-gpg-sign origin main", hook_path)
    assert returncode == 2
    assert "gpg" in stderr.lower()


def test_allows_non_git_commands(hook_path):
    """Non-git commands should be allowed."""
    returncode, stdout, stderr = run_hook("make test", hook_path)
    assert returncode == 0


def test_blocks_commit_with_no_verify_in_chained_command(hook_path):
    """Chained commands with git commit --no-verify should be blocked."""
    returncode, stdout, stderr = run_hook("echo test && git commit --no-verify -m 'test'", hook_path)
    assert returncode == 2
