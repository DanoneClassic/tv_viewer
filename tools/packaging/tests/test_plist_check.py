import os
import plistlib

from tools.packaging.cli import main

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
REAL_PLIST = os.path.join(ROOT, "mac", "Resources", "Info.plist")

VALID = {
    "CFBundleIdentifier": "dev.tvcast.mac",
    "CFBundleExecutable": "TVCast",
    "CFBundleIconFile": "AppIcon",
    "CFBundleShortVersionString": "0.1.0",
    "LSUIElement": True,
    "NSLocalNetworkUsageDescription": "Finds TVs on your network.",
    "NSBonjourServices": ["_tvcast._tcp"],
    "NSScreenCaptureUsageDescription": "Mirrors your screen.",
}


def write(tmp_path, data):
    path = tmp_path / "Info.plist"
    path.write_bytes(plistlib.dumps(data))
    return str(path)


def test_shipped_info_plist_passes_the_check():
    assert main(["check-plist", REAL_PLIST]) == 0


def test_valid_plist_is_accepted(tmp_path, capsys):
    assert main(["check-plist", write(tmp_path, VALID)]) == 0
    assert "ok" in capsys.readouterr().out


def test_each_missing_key_is_reported_and_fails_the_gate(tmp_path, capsys):
    for key in ("LSUIElement", "NSLocalNetworkUsageDescription", "NSBonjourServices",
                "NSScreenCaptureUsageDescription", "CFBundleIdentifier", "CFBundleIconFile"):
        broken = {k: v for k, v in VALID.items() if k != key}
        assert main(["check-plist", write(tmp_path, broken)]) == 1
        assert key in capsys.readouterr().out


def test_menu_bar_app_must_hide_its_dock_icon(tmp_path, capsys):
    assert main(["check-plist", write(tmp_path, dict(VALID, LSUIElement=False))]) == 1
    assert "LSUIElement" in capsys.readouterr().out


def test_bonjour_must_declare_the_tvcast_service(tmp_path, capsys):
    assert main(["check-plist", write(tmp_path, dict(VALID, NSBonjourServices=["_http._tcp"]))]) == 1
    assert "_tvcast._tcp" in capsys.readouterr().out


def test_empty_usage_description_is_rejected(tmp_path):
    assert main(["check-plist", write(tmp_path, dict(VALID, NSLocalNetworkUsageDescription=" "))]) == 1


def test_unreadable_plist_is_an_input_error(tmp_path):
    bad = tmp_path / "bad.plist"
    bad.write_text("not a plist")
    assert main(["check-plist", str(bad)]) == 2
    assert main(["check-plist", str(tmp_path / "missing.plist")]) == 2


def test_missing_command_is_a_usage_error():
    assert main([]) == 2
