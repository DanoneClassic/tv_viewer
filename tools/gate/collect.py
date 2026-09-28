"""Read gate inputs from disk: the logs and reports that tools.quiet, tools.crap and mutation runs write."""

import glob
import json
import os
import re
from dataclasses import dataclass, field
from typing import Dict, List

_TEST_LOG = re.compile(r"^test-[\w-]+\.log$")


@dataclass
class Inputs:
    test_logs: Dict[str, str] = field(default_factory=dict)
    statuses: Dict[str, int] = field(default_factory=dict)
    crap: Dict[str, List[dict]] = field(default_factory=dict)
    muter: Dict[str, str] = field(default_factory=dict)
    pit: Dict[str, str] = field(default_factory=dict)


def _read(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def _glob(root: str, pattern: str) -> List[str]:
    return sorted(os.path.relpath(p, root) for p in glob.glob(os.path.join(root, pattern)))


def collect_reports(root: str) -> Inputs:
    found = Inputs()
    for rel in _glob(root, "reports/test-*.log"):
        name = os.path.basename(rel)
        if _TEST_LOG.match(name):
            found.test_logs[name[:-4]] = _read(os.path.join(root, rel))
    status_path = os.path.join(root, "reports", "gate", "status.json")
    if os.path.exists(status_path):
        found.statuses = json.loads(_read(status_path))
    for rel in _glob(root, "reports/crap/*/crap.json"):
        found.crap[rel] = json.loads(_read(os.path.join(root, rel)))
    for rel in _glob(root, "reports/mutation/*/report.txt"):
        found.muter[rel] = _read(os.path.join(root, rel))
    for pattern in ("tv/*/build/reports/pitest/mutations.xml", "tv/*/build/reports/pitest/*/mutations.xml"):
        for rel in _glob(root, pattern):
            found.pit[rel] = _read(os.path.join(root, rel))
    return found
