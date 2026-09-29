import os
import subprocess

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


def dry_run(paths, tmp_path):
    env = dict(os.environ, DRY_RUN="1", CHANGED_PATHS=" ".join(paths))
    result = subprocess.run(
        ["make", "-s", "gate-changed", f"CHANGED_OUT={tmp_path}/changed.json"],
        cwd=REPO_ROOT, env=env, capture_output=True, text=True,
    )
    assert result.returncode == 0, result.stderr
    return [line[2:] for line in result.stdout.splitlines() if line.startswith("+ ")]


def test_swift_change_runs_filtered_tests_arch_crap_and_muter_for_changed_files(tmp_path):
    commands = dry_run(["mac/Sources/CastDomain/State.swift"], tmp_path)
    joined = "\n".join(commands)
    assert "--filter CastDomainTests" in joined and "--filter TVCastAppTests" in joined
    assert "--filter CastProtocolTests" not in joined
    assert any(c.startswith("make arch") for c in commands)
    assert "tools.crap swift" in joined and "--changed-since" in joined
    assert "mutation-mac FILES=Sources/CastDomain/State.swift" in joined
    assert "gradlew" not in joined


def test_kotlin_change_runs_module_tests_and_pit_for_changed_classes_only(tmp_path):
    commands = dry_run(["tv/protocol/src/main/kotlin/dev/tvcast/protocol/FrameReassembler.kt"], tmp_path)
    joined = "\n".join(commands)
    assert ":protocol:test" in joined and ":transport:test" in joined
    assert "mutation-tv MODULE=protocol CLASSES=dev.tvcast.protocol.FrameReassembler*" in joined
    assert "swift test" not in joined


def test_nothing_changed_still_checks_architecture_only(tmp_path):
    commands = dry_run(["docs/plan.md"], tmp_path)
    assert commands == ["make arch"]


def test_build_definition_change_falls_back_to_full_gate(tmp_path):
    assert dry_run(["Makefile"], tmp_path) == ["make gate"]


def test_full_gate_target_is_unchanged_and_not_incremental():
    result = subprocess.run(["make", "-n", "gate"], cwd=REPO_ROOT, capture_output=True, text=True)
    assert "tools.changed" not in result.stdout
    assert "--filter" not in result.stdout
    assert "pitTargetClasses" not in result.stdout
