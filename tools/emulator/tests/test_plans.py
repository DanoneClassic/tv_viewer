from tools.emulator.parsers import Device, Forward, Redirect
from tools.emulator.plans import (
    AVD_NAME,
    SYSTEM_IMAGE,
    plan_avd,
    plan_boot,
    plan_install,
    plan_link,
)


def cmds(steps):
    return [step.cmd for step in steps]


def test_avd_is_created_when_missing_and_image_installed():
    steps = plan_avd(avds=[], installed=[SYSTEM_IMAGE])
    assert len(steps) == 1
    assert steps[0].cmd[:3] == ["avdmanager", "create", "avd"]
    assert AVD_NAME in steps[0].cmd
    assert SYSTEM_IMAGE in steps[0].cmd
    assert "tv_1080p" in steps[0].cmd


def test_avd_creation_tolerates_avdmanager_devices_xml_warning_exit_code():
    assert plan_avd(avds=[], installed=[SYSTEM_IMAGE])[0].ignore_failure is True


def test_avd_is_not_recreated_when_it_exists():
    assert plan_avd(avds=[AVD_NAME], installed=[SYSTEM_IMAGE]) == []


def test_missing_system_image_is_installed_before_avd_creation():
    steps = plan_avd(avds=[], installed=["emulator"])
    assert cmds(steps)[0] == ["sdkmanager", "--install", SYSTEM_IMAGE]
    assert steps[1].cmd[:3] == ["avdmanager", "create", "avd"]


def test_boot_is_skipped_when_emulator_is_online():
    assert plan_boot([Device("emulator-5554", "device")]) == []


def test_boot_starts_detached_emulator_when_no_device():
    steps = plan_boot([])
    assert steps[0].cmd[:3] == ["emulator", "-avd", AVD_NAME]
    assert "-no-snapshot-save" in steps[0].cmd
    assert steps[0].detached is True


def test_boot_starts_emulator_when_only_offline_entry_is_not_a_second_instance():
    assert plan_boot([Device("emulator-5554", "offline")]) == []


def test_link_adds_forward_and_redirect_when_absent():
    steps = plan_link(forwards=[], redirects=[])
    assert cmds(steps) == [
        ["adb", "forward", "tcp:47800", "tcp:47800"],
        ["adb", "emu", "redir", "add", "udp:47801:47801"],
    ]


def test_link_is_idempotent_when_already_linked():
    steps = plan_link(
        forwards=[Forward("emulator-5554", "tcp:47800", "tcp:47800")],
        redirects=[Redirect("udp:47801", "47801")],
    )
    assert steps == []


def test_link_replaces_stale_redirect_with_other_guest_port():
    steps = plan_link(forwards=[], redirects=[Redirect("udp:47801", "9999")])
    assert cmds(steps)[1:] == [
        ["adb", "emu", "redir", "del", "udp:47801"],
        ["adb", "emu", "redir", "add", "udp:47801:47801"],
    ]


def test_link_replaces_stale_forward_with_other_remote_port():
    steps = plan_link(
        forwards=[Forward("emulator-5554", "tcp:47800", "tcp:1234")],
        redirects=[Redirect("udp:47801", "47801")],
    )
    assert cmds(steps) == [["adb", "forward", "--remove", "tcp:47800"], ["adb", "forward", "tcp:47800", "tcp:47800"]]


def test_install_then_launch_from_leanback_launcher():
    steps = plan_install("app-debug.apk")
    assert cmds(steps) == [
        ["adb", "install", "-r", "app-debug.apk"],
        ["adb", "shell", "monkey", "-p", "dev.tvcast.tv", "-c", "android.intent.category.LEANBACK_LAUNCHER", "1"],
    ]
