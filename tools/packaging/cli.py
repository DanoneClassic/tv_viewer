"""CLI: python3 -m tools.packaging {check-plist PATH | dmg-name VERSION}

Exit codes: 0 ok, 1 bundle metadata violates the contract, 2 usage or input error.
Used by mac/scripts/bundle.sh and dmg.sh so the checks run on any OS (plistlib only).
"""

import plistlib
import re
import sys
from typing import List, Optional, Sequence

REQUIRED_STRINGS = (
    "CFBundleIdentifier",
    "CFBundleExecutable",
    "CFBundleIconFile",
    "NSLocalNetworkUsageDescription",
    "NSScreenCaptureUsageDescription",
)
BONJOUR_SERVICE = "_tvcast._tcp"
VERSION_RE = re.compile(r"^[0-9]+(\.[0-9]+)*(-[0-9A-Za-z.]+)?$")


def plist_problems(info: dict) -> List[str]:
    problems = []
    for key in REQUIRED_STRINGS:
        value = info.get(key)
        if not isinstance(value, str) or not value.strip():
            problems.append(f"{key} is missing or empty")
    # Without LSUIElement the menu bar app would also show a Dock icon.
    if info.get("LSUIElement") is not True:
        problems.append("LSUIElement must be true (menu bar app)")
    if BONJOUR_SERVICE not in (info.get("NSBonjourServices") or []):
        problems.append(f"NSBonjourServices must contain {BONJOUR_SERVICE}")
    return problems


def _check_plist(path: str) -> int:
    try:
        with open(path, "rb") as handle:
            info = plistlib.load(handle)
    except (OSError, plistlib.InvalidFileException, ValueError) as exc:
        print(f"cannot read {path}: {exc}", file=sys.stderr)
        return 2
    problems = plist_problems(info)
    for problem in problems:
        print(f"FAIL {problem}")
    if problems:
        return 1
    print(f"ok {path}")
    return 0


def _dmg_name(version: str) -> int:
    if not VERSION_RE.match(version):
        print(f"bad version {version!r}", file=sys.stderr)
        return 2
    print(f"TVCast-{version}.dmg")
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if len(args) == 2 and args[0] == "check-plist":
        return _check_plist(args[1])
    if len(args) == 2 and args[0] == "dmg-name":
        return _dmg_name(args[1])
    print("usage: python3 -m tools.packaging {check-plist PATH | dmg-name VERSION}", file=sys.stderr)
    return 2
