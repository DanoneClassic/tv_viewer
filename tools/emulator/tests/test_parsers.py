import os

import pytest

from tools.emulator.parsers import (
    Device,
    Forward,
    Redirect,
    parse_avd_names,
    parse_boot_completed,
    parse_devices,
    parse_forwards,
    parse_installed_packages,
    parse_redirects,
)

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture(name: str) -> str:
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as handle:
        return handle.read()


def test_avd_list_without_virtual_devices_is_empty():
    assert parse_avd_names(fixture("avdmanager_list_avd_empty.txt")) == []


def test_avd_list_returns_created_device_name():
    assert parse_avd_names(fixture("avdmanager_list_avd_tvcast.txt")) == ["tvcast_atv"]


def test_devices_without_emulator_is_empty():
    assert parse_devices(fixture("adb_devices_none.txt")) == []


def test_devices_lists_serial_and_state():
    assert parse_devices(fixture("adb_devices_emulator.txt")) == [Device("emulator-5554", "device")]


def test_devices_reports_offline_state():
    assert parse_devices("List of devices attached\nemulator-5554\toffline\n\n") == [
        Device("emulator-5554", "offline")
    ]


def test_forward_list_empty():
    assert parse_forwards(fixture("adb_forward_list_empty.txt")) == []


def test_forward_list_parses_local_and_remote():
    assert parse_forwards(fixture("adb_forward_list_control.txt")) == [
        Forward("emulator-5554", "tcp:47800", "tcp:47800")
    ]


def test_redirects_empty_when_none_active():
    assert parse_redirects(fixture("adb_emu_redir_list_empty.txt")) == []


def test_redirects_parse_host_and_guest():
    assert parse_redirects(fixture("adb_emu_redir_list_media.txt")) == [Redirect("udp:47801", "47801")]


@pytest.mark.parametrize("text,expected", [("1\n", True), ("0\n", False), ("", False)])
def test_boot_completed_only_for_one(text, expected):
    assert parse_boot_completed(text) is expected


def test_installed_packages_contain_tv_system_image():
    packages = parse_installed_packages(fixture("sdkmanager_list_installed.txt"))
    assert "system-images;android-34;android-tv;arm64-v8a" in packages
    assert "emulator" in packages
    assert "Path" not in packages
