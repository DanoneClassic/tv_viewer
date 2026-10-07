"""CLI: python3 -m tools.emulator {up,link,install} [--dry-run]

Exit codes: 0 ok, 1 environment not ready / command failed, 2 usage or input error.
Read-only queries always run; with --dry-run every mutating step is printed instead of executed.
"""

import argparse
import os
import subprocess
import sys
import time
from typing import Callable, List, Optional, Sequence, Tuple

from tools.emulator import parsers
from tools.emulator.plans import Step, plan_avd, plan_boot, plan_install, plan_link

DEFAULT_APK = "tv/app/build/outputs/apk/debug/app-debug.apk"
POLL_SECONDS = 2
EMULATOR_LOG = "reports/emulator.log"


class SubprocessRunner:
    def run(self, cmd: Sequence[str], detached: bool = False) -> Tuple[int, str]:
        try:
            if detached:
                os.makedirs(os.path.dirname(EMULATOR_LOG), exist_ok=True)
                with open(EMULATOR_LOG, "wb") as log:
                    subprocess.Popen(list(cmd), stdout=log, stderr=subprocess.STDOUT,
                                     stdin=subprocess.DEVNULL, start_new_session=True)
                return 0, ""
            result = subprocess.run(list(cmd), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    stdin=subprocess.DEVNULL)
        except OSError as exc:
            return 127, f"cannot run {cmd[0]!r}: {exc}"
        return result.returncode, result.stdout.decode("utf-8", errors="replace")


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.emulator")
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("up", "link", "install"):
        command = sub.add_parser(name)
        command.add_argument("--dry-run", action="store_true")
        if name == "up":
            command.add_argument("--timeout", type=int, default=240, help="seconds to wait for boot")
        if name == "install":
            command.add_argument("--apk", default=DEFAULT_APK)
    return parser


def main(argv: Optional[List[str]] = None, runner=None, sleep: Callable[[float], None] = time.sleep) -> int:
    try:
        args = build_arg_parser().parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2
    runner = runner or SubprocessRunner()
    handler = {"up": _up, "link": _link, "install": _install}[args.command]
    return handler(args, runner, sleep)


def _execute(steps: Sequence[Step], runner, dry_run: bool) -> bool:
    for step in steps:
        text = " ".join(step.cmd)
        if dry_run:
            print(f"[dry-run] {text}")
            continue
        print(f"+ {text}")
        code, output = runner.run(step.cmd, detached=step.detached)
        if code != 0 and not step.ignore_failure:
            print(f"error: {text} exited {code}\n{output}", file=sys.stderr)
            return False
    return True


def _query(runner, cmd: Sequence[str]) -> str:
    return runner.run(cmd)[1]


def _emulator_online(runner) -> bool:
    devices = parsers.parse_devices(_query(runner, ["adb", "devices"]))
    return any(d.serial.startswith("emulator-") and d.state == "device" for d in devices)


def _up(args, runner, sleep) -> int:
    avds = parsers.parse_avd_names(_query(runner, ["avdmanager", "list", "avd"]))
    installed = parsers.parse_installed_packages(_query(runner, ["sdkmanager", "--list_installed"]))
    avd_steps = plan_avd(avds, installed)
    if not _execute(avd_steps, runner, args.dry_run):
        return 1
    if avd_steps and not args.dry_run:
        # avdmanager exits non-zero for TV images (devices.xml warning) even on success, so verify the result.
        if "tvcast_atv" not in parsers.parse_avd_names(_query(runner, ["avdmanager", "list", "avd"])):
            print("error: AVD tvcast_atv was not created", file=sys.stderr)
            return 1
    devices = parsers.parse_devices(_query(runner, ["adb", "devices"]))
    if not _execute(plan_boot(devices), runner, args.dry_run):
        return 1
    if args.dry_run:
        return 0
    return _wait_for_boot(args.timeout, runner, sleep)


def _wait_for_boot(timeout: int, runner, sleep) -> int:
    waited = 0
    while True:
        if parsers.parse_boot_completed(_query(runner, ["adb", "shell", "getprop", "sys.boot_completed"])):
            print("emulator boot completed")
            return 0
        if waited >= timeout:
            print(f"error: emulator did not finish booting within {timeout}s (see {EMULATOR_LOG})", file=sys.stderr)
            return 1
        sleep(POLL_SECONDS)
        waited += POLL_SECONDS


def _link(args, runner, sleep) -> int:
    if not args.dry_run and not _emulator_online(runner):
        print("error: no emulator online; run `make emu-up` first", file=sys.stderr)
        return 1
    forwards = parsers.parse_forwards(_query(runner, ["adb", "forward", "--list"]))
    redirects = parsers.parse_redirects(_query(runner, ["adb", "emu", "redir", "list"]))
    return 0 if _execute(plan_link(forwards, redirects), runner, args.dry_run) else 1


def _install(args, runner, sleep) -> int:
    if not args.dry_run:
        if not os.path.exists(args.apk):
            print(f"error: {args.apk} not found; run `make tv-apk` first", file=sys.stderr)
            return 2
        if not _emulator_online(runner):
            print("error: no emulator online; run `make emu-up` first", file=sys.stderr)
            return 1
    return 0 if _execute(plan_install(args.apk), runner, args.dry_run) else 1
