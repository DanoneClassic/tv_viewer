"""Regression tests for mac/scripts/mutation-mac.sh (the `make mutation-mac`
entry point). Drives the script through subprocess with a fake, fast
MUTATION_MAC_COMMAND so no real Muter/swift build ever runs here.
"""
import os
import subprocess
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
SCRIPT = REPO_ROOT / "mac" / "scripts" / "mutation-mac.sh"


def run_script(env_overrides: dict, cwd: Path, timeout: float = 20) -> subprocess.CompletedProcess:
    env = {**os.environ, **env_overrides}
    return subprocess.run(
        ["bash", str(SCRIPT)],
        env=env,
        cwd=str(cwd),
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def make_fake_mac_dir(tmp_path: Path) -> Path:
    # mutation-mac.sh operates relative to a mac/ directory that has
    # Sources/ (for MODULE filtering) and a muter.conf.yml.
    mac_dir = tmp_path / "mac"
    (mac_dir / "Sources" / "CastDomain").mkdir(parents=True)
    (mac_dir / "Sources" / "CastDomain" / "Thing.swift").write_text("// thing\n")
    (mac_dir / "muter.conf.yml").write_text("executable: scripts/muter-test.sh\narguments: []\n")
    (tmp_path / "reports" / "mutation" / "mac").mkdir(parents=True)
    return mac_dir


def test_script_exists_and_is_executable():
    assert SCRIPT.is_file()
    assert os.access(SCRIPT, os.X_OK)


def test_kills_a_hanging_run_and_returns_non_zero_within_budget(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    start = time.monotonic()
    result = run_script(
        {"MUTATION_BUDGET": "1", "MUTATION_MAC_COMMAND": "sleep 30"},
        cwd=mac_dir,
    )
    elapsed = time.monotonic() - start
    assert elapsed < 10, f"took {elapsed:.1f}s, should be killed well under the 30s hang"
    assert result.returncode != 0
    assert "BUDGET EXCEEDED" in result.stderr


def test_always_cleans_up_mac_mutated_and_muter_logs_even_on_failure(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    (tmp_path / "mac_mutated").mkdir()
    (mac_dir / "muter_logs").mkdir()

    result = run_script(
        {"MUTATION_BUDGET": "5", "MUTATION_MAC_COMMAND": "bash -c 'exit 1'"},
        cwd=mac_dir,
    )

    assert result.returncode != 0
    assert not (tmp_path / "mac_mutated").exists()
    assert not (mac_dir / "muter_logs").exists()


def test_cleans_up_even_when_run_succeeds(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    (tmp_path / "mac_mutated").mkdir()
    (mac_dir / "muter_logs").mkdir()

    result = run_script(
        {"MUTATION_BUDGET": "5", "MUTATION_MAC_COMMAND": "true"},
        cwd=mac_dir,
    )

    assert result.returncode == 0
    assert not (tmp_path / "mac_mutated").exists()
    assert not (mac_dir / "muter_logs").exists()


def test_prints_progress_with_module_and_budget(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    result = run_script(
        {"MUTATION_BUDGET": "5", "MUTATION_MAC_COMMAND": "true", "MODULE": "CastDomain"},
        cwd=mac_dir,
    )
    assert result.returncode == 0
    assert "CastDomain" in result.stdout
    assert "5" in result.stdout


def test_passes_each_module_file_as_its_own_flag_and_skips_update_check(tmp_path):
    # Muter's argument parser rejects a space-separated file list and must
    # never phone home (the project is offline-only).
    mac_dir = make_fake_mac_dir(tmp_path)
    (mac_dir / "Sources" / "CastDomain" / "Other.swift").write_text("// other\n")
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    fake_muter = fake_bin / "muter"
    fake_muter.write_text('#!/bin/bash\nfor a in "$@"; do echo "ARG:$a"; done\n')
    fake_muter.chmod(0o755)

    result = run_script(
        {"MUTATION_BUDGET": "5", "MODULE": "CastDomain",
         "PATH": f"{fake_bin}:{os.environ['PATH']}"},
        cwd=mac_dir,
    )

    assert result.returncode == 0
    args = [l[4:] for l in result.stdout.splitlines() if l.startswith("ARG:")]
    assert args.count("--files-to-mutate") == 2
    assert "Sources/CastDomain/Thing.swift" in args
    assert "Sources/CastDomain/Other.swift" in args
    assert "--skip-update-check" in args
