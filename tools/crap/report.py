"""Turn function metrics into a CRAP report: score, gate, JSON and Markdown."""

import json
import os
from dataclasses import asdict, dataclass
from typing import Dict, List, Set

from tools.crap.allowlist import Allowlist
from tools.crap.changed import lines_for_file, span_intersects_changed
from tools.crap.formula import crap_score
from tools.crap.model import FunctionMetric


@dataclass(frozen=True)
class ReportRow:
    file: str
    line: int
    function: str
    comp: float
    cov: float
    crap: float
    allowlisted: bool
    changed: bool
    violates: bool


def evaluate(
    metrics: List[FunctionMetric],
    allowlist: Allowlist,
    max_score: float,
    max_changed: float,
    changed_lines: Dict[str, Set[int]],
) -> List[ReportRow]:
    rows = []
    for metric in metrics:
        score = crap_score(metric.comp, metric.cov)
        allowlisted = allowlist.matches(metric.file, metric.function)
        changed = span_intersects_changed(
            lines_for_file(changed_lines, metric.file), metric.start_line, metric.end_line
        )
        threshold = max_changed if changed else max_score
        violates = (not allowlisted) and score > threshold
        rows.append(
            ReportRow(
                file=metric.file,
                line=metric.start_line,
                function=metric.function,
                comp=metric.comp,
                cov=metric.cov,
                crap=score,
                allowlisted=allowlisted,
                changed=changed,
                violates=violates,
            )
        )
    return sorted(rows, key=lambda r: r.crap, reverse=True)


def has_violations(rows: List[ReportRow]) -> bool:
    return any(row.violates for row in rows)


def write_json(rows: List[ReportRow], path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump([asdict(row) for row in rows], handle, indent=2)
        handle.write("\n")


def write_md(rows: List[ReportRow], path: str, max_score: float, max_changed: float) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    violations = [row for row in rows if row.violates]
    lines = ["# CRAP report", ""]
    lines.append(f"Thresholds: max {max_score}, max-changed {max_changed}.")
    lines.append("")
    lines.append("## Violations")
    lines.append("")
    lines.extend(_table(violations) if violations else ["_none_", ""])
    lines.append("")
    lines.append("## All functions")
    lines.append("")
    lines.extend(_table(rows))
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")


def _table(rows: List[ReportRow]) -> List[str]:
    header = ["| score | comp | cov | file:line | function | allowlisted |", "|---|---|---|---|---|---|"]
    body = [
        "| {crap:.1f} | {comp:g} | {cov:.0%} | {file}:{line} | {function} | {allowlisted} |".format(
            crap=row.crap,
            comp=row.comp,
            cov=row.cov,
            file=row.file,
            line=row.line,
            function=row.function,
            allowlisted="yes" if row.allowlisted else "",
        )
        for row in rows
    ]
    return header + body
