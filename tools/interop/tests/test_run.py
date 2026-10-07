"""tools/interop/run.sh: starts the fake TV, runs a command against it, always stops it."""
import os
import re
import subprocess
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "tools" / "interop" / "run.sh"


def run(command: str, **extra_env: str) -> subprocess.CompletedProcess:
    env = {**os.environ, "INTEROP_TEST_CMD": command, **extra_env}
    return subprocess.run(["bash", str(SCRIPT)], cwd=ROOT, env=env, capture_output=True, text=True, timeout=240)


def cli_pids() -> set[str]:
    out = subprocess.run(["pgrep", "-f", "dev.tvcast.receivercli.MainKt"], capture_output=True, text=True).stdout
    return set(out.split())


@pytest.fixture(autouse=True)
def no_cli_before_and_after():
    before = cli_pids()
    yield
    deadline = time.time() + 5
    while cli_pids() - before and time.time() < deadline:
        time.sleep(0.1)
    assert cli_pids() - before == set(), "receiver-cli left running"


def test_the_command_sees_the_port_and_the_pin_of_a_listening_cli():
    result = run('nc -z 127.0.0.1 "$TVCAST_INTEROP_PORT" && echo "pin=$TVCAST_INTEROP_PIN"', TVCAST_INTEROP_PIN="4821")

    assert result.returncode == 0, result.stderr
    assert "pin=4821" in result.stdout


def test_the_pin_defaults_to_four_digits():
    result = run('echo "pin=$TVCAST_INTEROP_PIN"')

    assert re.search(r"pin=[0-9]{4}\b", result.stdout)


def test_the_commands_exit_code_is_the_scripts():
    assert run("exit 7").returncode == 7


def test_the_cli_is_stopped_even_when_the_command_fails():
    result = run('echo "$TVCAST_INTEROP_PORT" > /dev/null; exit 1')

    assert result.returncode == 1


def test_the_cli_is_stopped_when_the_script_is_interrupted():
    proc = subprocess.Popen(
        ["bash", str(SCRIPT)], cwd=ROOT, env={**os.environ, "INTEROP_TEST_CMD": "sleep 60"},
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    deadline = time.time() + 60
    while not cli_pids() and time.time() < deadline:
        time.sleep(0.2)
    assert cli_pids(), "receiver-cli never started"

    proc.terminate()
    proc.wait(timeout=30)
