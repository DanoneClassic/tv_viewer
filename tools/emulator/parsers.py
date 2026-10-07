"""Parsers for the textual output of avdmanager, sdkmanager and adb (formats captured from real tools)."""

import re
from dataclasses import dataclass
from typing import List


@dataclass(frozen=True)
class Device:
    serial: str
    state: str


@dataclass(frozen=True)
class Forward:
    serial: str
    local: str
    remote: str


@dataclass(frozen=True)
class Redirect:
    host: str
    guest: str


def parse_avd_names(text: str) -> List[str]:
    return re.findall(r"^\s*Name:\s*(\S+)\s*$", text, flags=re.MULTILINE)


def parse_devices(text: str) -> List[Device]:
    devices = []
    for line in text.splitlines()[1:]:
        parts = line.split()
        if len(parts) == 2:
            devices.append(Device(parts[0], parts[1]))
    return devices


def parse_forwards(text: str) -> List[Forward]:
    return [Forward(*line.split()) for line in text.splitlines() if len(line.split()) == 3]


def parse_redirects(text: str) -> List[Redirect]:
    matches = re.findall(r"^ipv\d\s+(\S+)\s*=>\s*(\S+)\s*$", text, flags=re.MULTILINE)
    return [Redirect(host, guest) for host, guest in matches]


def parse_boot_completed(text: str) -> bool:
    return text.strip() == "1"


def parse_installed_packages(text: str) -> List[str]:
    packages = []
    for line in text.splitlines():
        match = re.match(r"^\s+(\S+)\s+\|\s+\S+\s+\|", line)
        if match and match.group(1) not in ("Path", "-------"):
            packages.append(match.group(1))
    return packages
