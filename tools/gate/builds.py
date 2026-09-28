"""Readers for build-gate results. Pure: callers pass file contents, not paths."""

import re
import xml.etree.ElementTree as ET
from typing import Dict, List, Optional

from tools.gate.verdict import Check
from tools.quiet.parsers import PARSERS

MAX_CRAP = 30
MAX_CRAP_CHANGED = 15
STRICT_MUTATION = 85  # domain / protocol (CLAUDE.md)
ADAPTER_MUTATION = 70  # adapters / presentation

_TEST_PARSERS = {"test-tools": "pytest", "test-mac": "swift", "test-tv": "gradle"}
_STRICT_MODULES = ("domain", "protocol")
_STRICT_SWIFT_PATH = re.compile(r"CastDomain|CastProtocol")
_MUTER_ROW = re.compile(r"^(\S+\.swift)\s+(\d+)\s+(\d+)\s*$", re.MULTILINE)
_PIT_MODULE = re.compile(r"(?:^|/)(tv/[^/]+)/build/")
_PIT_KILLED = {"KILLED", "TIMED_OUT", "MEMORY_ERROR"}


def _result(problems: List[str]) -> Check:
    return Check("fail" if problems else "pass", problems)


def check_tests(logs: Dict[str, str], statuses: Dict[str, int]) -> Check:
    names = sorted(set(logs) | set(statuses))
    if not names:
        return Check("fail", ["no test results found"])
    return _result([p for p in (_test_problem(n, logs.get(n), statuses.get(n)) for n in names) if p])


def _test_problem(name: str, log: Optional[str], status: Optional[int]) -> str:
    if status is not None:
        return f"{name}: exit status {status}" if status != 0 else ""
    parser = PARSERS[_TEST_PARSERS.get(name, "pytest")]
    summary = parser(log or "")
    if summary.failed == 0 and summary.passed == 0:
        return f"{name}: no test summary in log"
    if summary.failed == 0:
        return ""
    return f"{name}: {summary.failed} failed, first {summary.first_name} {summary.first_error}".rstrip()


def check_arch(status: Optional[int]) -> Check:
    if status is None:
        return Check("fail", ["no arch result (run with --run)"])
    return _result([f"make arch exit status {status}"] if status != 0 else [])


def _missing_report(target: str, status: Optional[int], required: bool) -> Check:
    if status:
        return Check("fail", [f"make {target} exit status {status} and no report"])
    if required and status is None:
        return Check("fail", [f"no make {target} result (run with --run)"])
    return Check("skipped", [f"no {target} report found"])


def check_crap(reports: Dict[str, List[dict]], status: Optional[int] = None, required: bool = False) -> Check:
    if not reports:
        return _missing_report("crap", status, required)
    problems = []
    for name in sorted(reports):
        for row in reports[name]:
            problem = _crap_problem(row)
            if problem:
                problems.append(problem)
    return _result(problems)


def _crap_problem(row: dict) -> str:
    if row.get("allowlisted"):
        return ""
    where = f"{row['file']} {row['function']}: CRAP {row['crap']}"
    if row["crap"] > MAX_CRAP:
        return f"{where} > {MAX_CRAP}"
    if row.get("changed") and row["crap"] > MAX_CRAP_CHANGED:
        return f"{where} > {MAX_CRAP_CHANGED} (changed)"
    return ""


def check_mutation(
    muter: Dict[str, str], pit: Dict[str, str], status: Optional[int] = None, required: bool = False
) -> Check:
    if not muter and not pit:
        return _missing_report("mutation", status, required)
    problems = []
    for path in sorted(pit):
        problems.extend(_pit_problems(path, pit[path]))
    for path in sorted(muter):
        problems.extend(_muter_problems(muter[path]))
    return _result(problems)


def _below(label: str, killed: float, total: float, threshold: int) -> List[str]:
    if total == 0 or killed * 100 >= threshold * total:
        return []
    return [f"{label}: mutation score {killed * 100 / total:.0f}% < {threshold}%"]


def _pit_problems(path: str, xml_text: str) -> List[str]:
    match = _PIT_MODULE.search(path)
    module = match.group(1) if match else path
    statuses = [m.get("status") for m in ET.fromstring(xml_text).iter("mutation")]
    viable = [s for s in statuses if s != "NON_VIABLE"]
    killed = sum(1 for s in viable if s in _PIT_KILLED)
    strict = module.rpartition("/")[2] in _STRICT_MODULES
    return _below(module, killed, len(viable), STRICT_MUTATION if strict else ADAPTER_MUTATION)


def _muter_problems(text: str) -> List[str]:
    if not _MUTER_ROW.search(text):
        return ["mac: no mutation score table in Muter report"]
    groups = {"domain/protocol": [0.0, 0.0], "adapters/presentation": [0.0, 0.0]}
    for path, count, score in _MUTER_ROW.findall(text):
        key = "domain/protocol" if _STRICT_SWIFT_PATH.search(path) else "adapters/presentation"
        groups[key][0] += int(count) * int(score) / 100
        groups[key][1] += int(count)
    thresholds = {"domain/protocol": STRICT_MUTATION, "adapters/presentation": ADAPTER_MUTATION}
    problems: List[str] = []
    for key, (killed, total) in groups.items():
        problems.extend(_below(f"mac {key}", killed, total, thresholds[key]))
    return problems
