"""Pure planning: given the observed emulator state, which commands are still needed (idempotent)."""

from dataclasses import dataclass
from typing import List, Sequence

from tools.emulator.parsers import Device, Forward, Redirect

AVD_NAME = "tvcast_atv"
SYSTEM_IMAGE = "system-images;android-34;android-tv;arm64-v8a"
DEVICE_PROFILE = "tv_1080p"
CONTROL_PORT = 47800
MEDIA_PORT = 47801
APP_ID = "dev.tvcast.tv"


@dataclass(frozen=True)
class Step:
    cmd: List[str]
    detached: bool = False
    # avdmanager prints a devices.xml error for TV images yet still creates the AVD; callers verify instead.
    ignore_failure: bool = False


def plan_avd(avds: Sequence[str], installed: Sequence[str]) -> List[Step]:
    if AVD_NAME in avds:
        return []
    steps = []
    if SYSTEM_IMAGE not in installed:
        steps.append(Step(["sdkmanager", "--install", SYSTEM_IMAGE]))
    create = ["avdmanager", "create", "avd", "-n", AVD_NAME, "-k", SYSTEM_IMAGE, "-d", DEVICE_PROFILE, "--force"]
    steps.append(Step(create, ignore_failure=True))
    return steps


def plan_boot(devices: Sequence[Device]) -> List[Step]:
    # An offline entry is an emulator that is still booting: starting a second one would fight over the AVD lock.
    if any(device.serial.startswith("emulator-") for device in devices):
        return []
    return [Step(["emulator", "-avd", AVD_NAME, "-no-snapshot-save", "-gpu", "host"], detached=True)]


def plan_link(forwards: Sequence[Forward], redirects: Sequence[Redirect]) -> List[Step]:
    return _plan_forward(forwards) + _plan_redirect(redirects)


def _plan_forward(forwards: Sequence[Forward]) -> List[Step]:
    local, remote = f"tcp:{CONTROL_PORT}", f"tcp:{CONTROL_PORT}"
    existing = [f for f in forwards if f.local == local]
    if any(f.remote == remote for f in existing):
        return []
    steps = [Step(["adb", "forward", "--remove", local])] if existing else []
    return steps + [Step(["adb", "forward", local, remote])]


def _plan_redirect(redirects: Sequence[Redirect]) -> List[Step]:
    host = f"udp:{MEDIA_PORT}"
    existing = [r for r in redirects if r.host == host]
    if any(r.guest == str(MEDIA_PORT) for r in existing):
        return []
    steps = [Step(["adb", "emu", "redir", "del", host])] if existing else []
    return steps + [Step(["adb", "emu", "redir", "add", f"{host}:{MEDIA_PORT}"])]


def plan_install(apk: str) -> List[Step]:
    launch = ["adb", "shell", "monkey", "-p", APP_ID, "-c", "android.intent.category.LEANBACK_LAUNCHER", "1"]
    return [Step(["adb", "install", "-r", apk]), Step(launch)]
