"""Tests for block-test-disabled hook."""

import json
import subprocess
import pytest
import os


@pytest.fixture
def hook_path():
    """Return path to the hook script."""
    project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__))))
    return os.path.join(project_root, ".claude", "hooks", "block-test-disabled.sh")


def run_hook(old_content, new_content, path="Test.swift", hook_path=None):
    """Run hook with given file content."""
    data = {
        "file_path": path,
        "old_string": old_content,
        "new_string": new_content,
    }
    proc = subprocess.run(
        ["bash", hook_path],
        input=json.dumps(data),
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def test_allows_non_test_file(hook_path):
    """Non-test files should be allowed."""
    returncode, _, _ = run_hook("", "@Disabled", "Encoder.swift", hook_path)
    assert returncode == 0


def test_allows_test_without_disabled_markers(hook_path):
    """Test files without disabled markers should be allowed."""
    returncode, _, _ = run_hook("", "func test() {}", "Tests.swift", hook_path)
    assert returncode == 0


def test_blocks_swift_disabled_annotation(hook_path):
    """Adding @Disabled to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", "@Disabled", "MyTests.swift", hook_path)
    assert returncode == 2
    assert "Disabled" in stderr or "disabled" in stderr.lower()


def test_blocks_swift_disabled_method(hook_path):
    """Adding .disabled( to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", ".disabled(", "MyTests.swift", hook_path)
    assert returncode == 2


def test_blocks_swift_skip(hook_path):
    """Adding XCTSkip to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", "XCTSkip", "MyTests.swift", hook_path)
    assert returncode == 2


def test_blocks_kotlin_ignore_annotation(hook_path):
    """Adding @Ignore to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", "@Ignore", "MyTest.kt", hook_path)
    assert returncode == 2


def test_blocks_kotlin_disabled_method(hook_path):
    """Adding .disabled( to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", ".disabled(", "MyTest.kt", hook_path)
    assert returncode == 2


def test_blocks_python_skip(hook_path):
    """Adding pytest.skip( to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", "pytest.skip(", "test_foo.py", hook_path)
    assert returncode == 2


def test_blocks_python_skip_decorator(hook_path):
    """Adding @pytest.mark.skip to test file should be blocked."""
    returncode, stdout, stderr = run_hook("", "@pytest.mark.skip", "test_foo.py", hook_path)
    assert returncode == 2


def test_allows_disabled_markers_in_non_test_files(hook_path):
    """@Disabled in non-test files should be allowed."""
    returncode, _, _ = run_hook("", "@Disabled\npublic void encode()", "Encoder.kt", hook_path)
    assert returncode == 0


def test_allows_removing_disabled_markers(hook_path):
    """Removing disabled markers should be allowed."""
    returncode, _, _ = run_hook("@Disabled", "", "MyTests.swift", hook_path)
    assert returncode == 0


def test_detects_test_files_in_tests_dir(hook_path):
    """Files in tests/ directory should be detected as test files."""
    returncode, stdout, stderr = run_hook("", "@Disabled", "tests/MyTest.swift", hook_path)
    assert returncode == 2


def test_detects_test_files_in_Tests_dir(hook_path):
    """Files in Tests/ directory should be detected as test files."""
    returncode, stdout, stderr = run_hook("", "@Disabled", "Tests/MyTest.swift", hook_path)
    assert returncode == 2


def test_detects_test_files_with_Tests_suffix(hook_path):
    """Files ending with Tests.swift should be detected as test files."""
    returncode, stdout, stderr = run_hook("", "@Disabled", "MyTests.swift", hook_path)
    assert returncode == 2
