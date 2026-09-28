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


def test_files_narrow_the_run_to_exactly_those_files_one_flag_each(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    (mac_dir / "Sources" / "CastDomain" / "Other.swift").write_text("// other\n")
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    fake_muter = fake_bin / "muter"
    fake_muter.write_text('#!/bin/bash\nfor a in "$@"; do echo "ARG:$a"; done\n')
    fake_muter.chmod(0o755)

    result = run_script(
        {"MUTATION_BUDGET": "5", "MODULE": "CastDomain",
         "FILES": "Sources/CastProtocol/A.swift Sources/CastProtocol/B.swift",
         "PATH": f"{fake_bin}:{os.environ['PATH']}"},
        cwd=mac_dir,
    )

    assert result.returncode == 0
    args = [l[4:] for l in result.stdout.splitlines() if l.startswith("ARG:")]
    files = [args[i + 1] for i, a in enumerate(args) if a == "--files-to-mutate"]
    assert files == ["Sources/CastProtocol/A.swift", "Sources/CastProtocol/B.swift"]


def test_makefile_forwards_files_only_when_set():
    def dry(*extra):
        return subprocess.run(["make", "-n", "mutation-mac", *extra], cwd=str(REPO_ROOT),
                              capture_output=True, text=True).stdout
    assert "FILES=" not in dry()
    assert "FILES=" in dry("FILES=Sources/CastProtocol/A.swift")


CASTDOMAIN = Path(__file__).parent / "fixtures" / "castdomain"


def test_a_finished_run_prints_and_writes_the_adjusted_summary(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    report_dir = tmp_path / "reports" / "mutation" / "mac"
    fake_muter = write_executable(tmp_path / "muter.sh", f'''
cat "{CASTDOMAIN / 'report.txt'}"
cp "{CASTDOMAIN / 'not-applied.txt'}" "{report_dir / 'not-applied.txt'}"
''')

    result = run_script({"MUTATION_BUDGET": "10", "MUTATION_MAC_COMMAND": str(fake_muter)},
                        cwd=mac_dir)

    assert result.returncode == 0, result.stderr
    assert "11/11" in result.stdout
    assert "WARNING" in result.stdout  # 5 of 16 not applied is over the 20 % share
    assert (report_dir / "summary.json").is_file()


def test_a_not_applied_record_from_an_earlier_run_is_discarded(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    report_dir = tmp_path / "reports" / "mutation" / "mac"
    (report_dir / "not-applied.txt").write_text("TVDevice_77_28_2730\n")
    fake_muter = write_executable(tmp_path / "muter.sh", f'cat "{CASTDOMAIN / "report.txt"}"\n')

    result = run_script({"MUTATION_BUDGET": "10", "MUTATION_MAC_COMMAND": str(fake_muter)},
                        cwd=mac_dir)

    assert result.returncode == 0, result.stderr
    assert "11/16" in result.stdout


def no_process_matches(pattern: str) -> bool:
    return subprocess.run(["pgrep", "-f", pattern], capture_output=True).returncode != 0


def kill_matching(pattern: str) -> None:
    subprocess.run(["pkill", "-KILL", "-f", pattern], capture_output=True)


def write_executable(path: Path, body: str) -> Path:
    path.write_text("#!/bin/bash\n" + body)
    path.chmod(0o755)
    return path


def test_budget_kill_reaches_descendants_that_left_the_process_group(tmp_path):
    # muter-test.sh uses `set -m`, so the swift build it starts runs in its
    # own process group and survives a kill of Muter's group.
    mac_dir = make_fake_mac_dir(tmp_path)
    marker = f"sleep {40000 + os.getpid() % 10000}"
    escaper = write_executable(tmp_path / "escaper.sh", f"set -m\n{marker} &\nwait\n")
    try:
        result = run_script(
            {"MUTATION_BUDGET": "1", "MUTATION_MAC_COMMAND": str(escaper)},
            cwd=mac_dir,
        )
        time.sleep(0.5)
        assert result.returncode != 0
        assert no_process_matches(marker), f"orphaned `{marker}` survived the budget kill"
    finally:
        kill_matching(marker)


def test_processes_still_running_inside_mac_mutated_are_killed_before_cleanup(tmp_path):
    # An orphan that was already reparented (outside any tree we can walk)
    # but still works on files in ../mac_mutated, like a stray swift-frontend.
    mac_dir = make_fake_mac_dir(tmp_path)
    mutated = (tmp_path / "mac_mutated").resolve()
    mutated.mkdir()
    straggler = write_executable(mutated / "straggler.sh", "while :; do sleep 0.2; done\n")
    launcher = write_executable(tmp_path / "launch.sh", f'( "{straggler}" & )\nexit 1\n')
    try:
        result = run_script(
            {"MUTATION_BUDGET": "10", "MUTATION_MAC_COMMAND": str(launcher)},
            cwd=mac_dir,
        )
        assert result.returncode != 0
        assert no_process_matches(str(straggler)), "a process under mac_mutated outlived cleanup"
        assert not mutated.exists()
    finally:
        kill_matching(str(straggler))


def test_cleanup_retries_while_mac_mutated_is_briefly_undeletable(tmp_path):
    # A build that is still flushing makes the first `rm -rf` fail with
    # "Directory not empty"; a permission lock reproduces that failure
    # deterministically and is lifted shortly after, like the writer ending.
    mac_dir = make_fake_mac_dir(tmp_path)
    locked = tmp_path / "mac_mutated" / ".build-muter" / "locked"
    locked.mkdir(parents=True)
    (locked / "obj.o").write_text("x")
    locked.chmod(0o555)
    # The path goes through the environment, not argv: cleanup kills every
    # process whose command line mentions mac_mutated.
    unlocker = subprocess.Popen(["bash", "-c", 'sleep 1.5; chmod 755 "$LOCKED"'],
                                env={**os.environ, "LOCKED": str(locked)})
    try:
        result = run_script(
            {"MUTATION_BUDGET": "5", "MUTATION_MAC_COMMAND": "true"},
            cwd=mac_dir,
        )
        assert result.returncode == 0, result.stderr
        assert not (tmp_path / "mac_mutated").exists()
    finally:
        unlocker.wait()
        if locked.exists():
            locked.chmod(0o755)


def test_cleanup_gives_up_after_a_bounded_retry_and_says_so(tmp_path):
    mac_dir = make_fake_mac_dir(tmp_path)
    locked = tmp_path / "mac_mutated" / "locked"
    locked.mkdir(parents=True)
    (locked / "obj.o").write_text("x")
    locked.chmod(0o555)
    try:
        start = time.monotonic()
        result = run_script(
            {"MUTATION_BUDGET": "5", "MUTATION_MAC_COMMAND": "true"},
            cwd=mac_dir,
        )
        elapsed = time.monotonic() - start
        assert elapsed < 15, f"cleanup retried for {elapsed:.1f}s"
        assert "could not remove" in result.stderr
    finally:
        locked.chmod(0o755)
