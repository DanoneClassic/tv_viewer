"""The shipped icon assets: both apps must carry a real icon, not a system placeholder."""

import os
import plistlib
import re
import struct

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
MAC_RESOURCES = os.path.join(ROOT, "mac", "Resources")
TV_MAIN = os.path.join(ROOT, "tv", "app", "src", "main")
TV_RES = os.path.join(TV_MAIN, "res")

# An adaptive icon layer is 108 dp; Android scales dp by these factors.
LAYER_PIXELS = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}


def png_size(path):
    with open(path, "rb") as handle:
        header = handle.read(24)
    assert header[:8] == b"\x89PNG\r\n\x1a\n", f"{path} is not a PNG"
    return struct.unpack(">II", header[16:24])


def icns_types(path):
    with open(path, "rb") as handle:
        data = handle.read()
    assert data[:4] == b"icns", f"{path} is not an icns file"
    types, offset = set(), 8
    while offset < len(data):
        kind, length = struct.unpack(">4sI", data[offset:offset + 8])
        types.add(kind.decode("ascii"))
        offset += length
    return types


def manifest():
    with open(os.path.join(TV_MAIN, "AndroidManifest.xml"), encoding="utf-8") as handle:
        return handle.read()


def test_mac_bundle_names_an_icon_file_that_is_shipped():
    with open(os.path.join(MAC_RESOURCES, "Info.plist"), "rb") as handle:
        info = plistlib.load(handle)
    assert info.get("CFBundleIconFile") == "AppIcon"
    assert os.path.isfile(os.path.join(MAC_RESOURCES, "AppIcon.icns"))


def test_mac_icon_covers_small_and_retina_sizes():
    # ic10 = 1024 px (512@2x), ic09 = 512 px, ic07 = 128 px; Finder and the DMG window use all three.
    assert {"ic10", "ic09", "ic07"} <= icns_types(os.path.join(MAC_RESOURCES, "AppIcon.icns"))


def test_mac_bundle_script_copies_the_icon_into_the_app():
    with open(os.path.join(ROOT, "mac", "scripts", "bundle.sh"), encoding="utf-8") as handle:
        assert "AppIcon.icns" in handle.read()


def test_tv_app_uses_its_own_launcher_icon():
    assert re.search(r'android:icon="@mipmap/ic_launcher"', manifest())
    assert "@android:drawable/sym_def_app_icon" not in manifest()


def test_tv_launcher_icon_is_adaptive_with_both_layers():
    with open(os.path.join(TV_RES, "mipmap-anydpi-v26", "ic_launcher.xml"), encoding="utf-8") as handle:
        xml = handle.read()
    assert "<adaptive-icon" in xml
    assert "@mipmap/ic_launcher_background" in xml
    assert "@mipmap/ic_launcher_foreground" in xml


@pytest.mark.parametrize("density,pixels", sorted(LAYER_PIXELS.items()))
@pytest.mark.parametrize("layer", ["ic_launcher_background", "ic_launcher_foreground"])
def test_tv_launcher_layer_has_the_size_of_its_density(layer, density, pixels):
    assert png_size(os.path.join(TV_RES, f"mipmap-{density}", f"{layer}.png")) == (pixels, pixels)


def test_tv_home_row_banner_is_320_by_180_at_xhdpi():
    assert 'android:banner="@drawable/banner"' in manifest()
    assert png_size(os.path.join(TV_RES, "drawable-xhdpi", "banner.png")) == (320, 180)
