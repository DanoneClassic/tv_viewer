import os

from tools.emulator.cli import main

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture(name: str) -> str:
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as handle:
        return handle.read()


class FakeRunner:
    """Answers read-only queries with captured real tool output and records everything else."""

    def __init__(self, avd="avdmanager_list_avd_empty.txt", devices="adb_devices_none.txt",
                 forwards="adb_forward_list_empty.txt", redirs="adb_emu_redir_list_empty.txt",
                 installed="sdkmanager_list_installed.txt", boot=("1",), create_works=True):
        self.avd, self.devices, self.forwards = avd, devices, forwards
        self.redirs, self.installed = redirs, installed
        self.boot = list(boot)
        self.create_works = create_works
        self.executed = []

    def run(self, cmd, detached=False):
        if cmd[:3] == ["avdmanager", "list", "avd"]:
            return 0, fixture(self.avd)
        if cmd[:2] == ["sdkmanager", "--list_installed"]:
            return 0, fixture(self.installed)
        if cmd[:2] == ["adb", "devices"]:
            return 0, fixture(self.devices)
        if cmd[:3] == ["adb", "forward", "--list"]:
            return 0, fixture(self.forwards)
        if cmd[:4] == ["adb", "emu", "redir", "list"]:
            return 0, fixture(self.redirs)
        if cmd[:4] == ["adb", "shell", "getprop", "sys.boot_completed"]:
            return 0, (self.boot.pop(0) if len(self.boot) > 1 else self.boot[0]) + "\n"
        self.executed.append(cmd)
        if cmd[:3] == ["avdmanager", "create", "avd"] and self.create_works:
            self.avd = "avdmanager_list_avd_tvcast.txt"
            return 1, "devices.xml warning"
        return 0, ""


def run_cli(argv, runner, **kwargs):
    sleeps = []
    code = main(argv, runner=runner, sleep=sleeps.append, **kwargs)
    return code, sleeps


def test_up_creates_avd_boots_emulator_and_waits_for_boot(capsys):
    runner = FakeRunner(boot=("", "", "1"))
    code, sleeps = run_cli(["up"], runner)
    assert code == 0
    assert runner.executed[0][:3] == ["avdmanager", "create", "avd"]
    assert runner.executed[1][:3] == ["emulator", "-avd", "tvcast_atv"]
    assert len(sleeps) == 2
    assert "boot completed" in capsys.readouterr().out


def test_up_is_a_noop_when_avd_exists_and_emulator_is_running():
    runner = FakeRunner(avd="avdmanager_list_avd_tvcast.txt", devices="adb_devices_emulator.txt")
    code, _ = run_cli(["up"], runner)
    assert code == 0
    assert runner.executed == []


def test_up_dry_run_prints_commands_without_executing(capsys):
    runner = FakeRunner()
    code, sleeps = run_cli(["up", "--dry-run"], runner)
    out = capsys.readouterr().out
    assert code == 0
    assert runner.executed == []
    assert sleeps == []
    assert "[dry-run] avdmanager create avd" in out
    assert "[dry-run] emulator -avd tvcast_atv" in out


def test_up_fails_when_avd_still_missing_after_creation():
    runner = FakeRunner(create_works=False)
    code, _ = run_cli(["up"], runner)
    assert code == 1


def test_up_fails_when_emulator_never_finishes_booting(capsys):
    runner = FakeRunner(avd="avdmanager_list_avd_tvcast.txt", boot=("",))
    code, sleeps = run_cli(["up", "--timeout", "10"], runner)
    assert code == 1
    assert sum(sleeps) >= 10
    assert "did not finish booting" in capsys.readouterr().err


def test_link_forwards_control_port_and_redirects_media_port():
    runner = FakeRunner(devices="adb_devices_emulator.txt")
    code, _ = run_cli(["link"], runner)
    assert code == 0
    assert runner.executed == [
        ["adb", "forward", "tcp:47800", "tcp:47800"],
        ["adb", "emu", "redir", "add", "udp:47801:47801"],
    ]


def test_link_twice_changes_nothing():
    runner = FakeRunner(devices="adb_devices_emulator.txt", forwards="adb_forward_list_control.txt",
                        redirs="adb_emu_redir_list_media.txt")
    code, _ = run_cli(["link"], runner)
    assert code == 0
    assert runner.executed == []


def test_link_without_running_emulator_is_a_gate_failure(capsys):
    code, _ = run_cli(["link"], FakeRunner())
    assert code == 1
    assert "make emu-up" in capsys.readouterr().err


def test_install_missing_apk_is_input_error(capsys):
    code, _ = run_cli(["install", "--apk", "/nonexistent/app-debug.apk"], FakeRunner(devices="adb_devices_emulator.txt"))
    assert code == 2
    assert "make tv-apk" in capsys.readouterr().err


def test_install_and_launch_existing_apk(tmp_path):
    apk = tmp_path / "app-debug.apk"
    apk.write_bytes(b"x")
    runner = FakeRunner(devices="adb_devices_emulator.txt")
    code, _ = run_cli(["install", "--apk", str(apk)], runner)
    assert code == 0
    assert runner.executed[0] == ["adb", "install", "-r", str(apk)]
    assert runner.executed[1][:4] == ["adb", "shell", "monkey", "-p"]


def test_install_dry_run_does_not_require_apk(capsys):
    code, _ = run_cli(["install", "--dry-run", "--apk", "/nonexistent.apk"], FakeRunner(devices="adb_devices_emulator.txt"))
    assert code == 0
    assert "[dry-run] adb install -r /nonexistent.apk" in capsys.readouterr().out


def test_unknown_command_is_usage_error():
    code, _ = run_cli(["fly"], FakeRunner())
    assert code == 2
