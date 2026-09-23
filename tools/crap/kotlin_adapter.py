"""Kotlin adapter: JaCoCo XML report -> per-method complexity and coverage.

Follows the JaCoCo report DTD (report/package/class/method/counter). Each
``<method>`` carries a COMPLEXITY counter (missed+covered = cyclomatic
complexity) and a LINE counter (covered / (missed+covered) = line
coverage). A method with no LINE counter data (missed+covered == 0, e.g. a
single-expression method JaCoCo attributes no lines to) is treated as
fully covered, matching the "0 lines -> cov 1.0" rule in CLAUDE.md.
"""

import xml.etree.ElementTree as ET
from dataclasses import dataclass
from typing import List

from tools.crap.model import FunctionMetric


@dataclass(frozen=True)
class JacocoMethod:
    name: str
    file: str
    line: int
    complexity_missed: int
    complexity_covered: int
    line_missed: int
    line_covered: int


def _counter(method_el, counter_type: str):
    for counter_el in method_el.findall("counter"):
        if counter_el.get("type") == counter_type:
            return int(counter_el.get("missed", 0)), int(counter_el.get("covered", 0))
    return 0, 0


def parse_jacoco_xml(text: str) -> List[JacocoMethod]:
    root = ET.fromstring(text)
    methods = []
    for package_el in root.findall("package"):
        package_name = package_el.get("name", "")
        for class_el in package_el.findall("class"):
            source_file = class_el.get("sourcefilename", "")
            file_path = f"{package_name}/{source_file}" if package_name else source_file
            for method_el in class_el.findall("method"):
                comp_missed, comp_covered = _counter(method_el, "COMPLEXITY")
                line_missed, line_covered = _counter(method_el, "LINE")
                methods.append(
                    JacocoMethod(
                        name=method_el.get("name", ""),
                        file=file_path,
                        line=int(method_el.get("line", 0)),
                        complexity_missed=comp_missed,
                        complexity_covered=comp_covered,
                        line_missed=line_missed,
                        line_covered=line_covered,
                    )
                )
    return methods


def _method_cov(method: JacocoMethod) -> float:
    total = method.line_missed + method.line_covered
    if total == 0:
        return 1.0
    return method.line_covered / total


def metrics_from_jacoco_xml(text: str) -> List[FunctionMetric]:
    metrics = []
    for method in parse_jacoco_xml(text):
        comp = method.complexity_missed + method.complexity_covered
        metrics.append(
            FunctionMetric(
                file=method.file,
                function=method.name,
                start_line=method.line,
                end_line=method.line,
                comp=comp,
                cov=_method_cov(method),
            )
        )
    return metrics
