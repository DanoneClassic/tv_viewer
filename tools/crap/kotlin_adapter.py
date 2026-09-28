"""Kotlin adapter: JaCoCo XML report -> per-method complexity and coverage.

Follows the JaCoCo report DTD (report/package/class/method/counter). Each
``<method>`` carries a COMPLEXITY counter (missed+covered = cyclomatic
complexity) and a LINE counter (covered / (missed+covered) = line
coverage). A method with no LINE counter data (missed+covered == 0, e.g. a
single-expression method JaCoCo attributes no lines to) is treated as
fully covered, matching the "0 lines -> cov 1.0" rule in CLAUDE.md.

JaCoCo's ``<method>`` element gives only a single starting ``line``
attribute, no end line, so a method's line range is *approximated*: within
each source file, methods are ordered by their start line and a method's
``end_line`` is the line just before the next method's start line. The
last method in a source file has no following sibling to bound it, so it
falls back to the highest line JaCoCo reports covered/missed for that
source file (from the per-file ``<sourcefile><line nr=.../>`` entries),
or its own start line when that is not past it. This is an approximation
(it can include trailing blank lines or a closing brace that "belongs" to
the enclosing class rather than the method), but it is sound for the
purpose here: detecting whether a git diff hunk falls inside a method's
body for the --changed-since gate.
"""

import xml.etree.ElementTree as ET
from dataclasses import dataclass
from typing import Dict, List

from tools.crap.model import FunctionMetric


@dataclass(frozen=True)
class JacocoMethod:
    name: str
    file: str
    line: int
    end_line: int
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
    raw_methods = []
    file_max_line: Dict[str, int] = {}
    for package_el in root.findall("package"):
        package_name = package_el.get("name", "")
        for class_el in package_el.findall("class"):
            source_file = class_el.get("sourcefilename", "")
            file_path = f"{package_name}/{source_file}" if package_name else source_file
            for method_el in class_el.findall("method"):
                comp_missed, comp_covered = _counter(method_el, "COMPLEXITY")
                line_missed, line_covered = _counter(method_el, "LINE")
                raw_methods.append(
                    dict(
                        name=method_el.get("name", ""),
                        file=file_path,
                        line=int(method_el.get("line", 0)),
                        complexity_missed=comp_missed,
                        complexity_covered=comp_covered,
                        line_missed=line_missed,
                        line_covered=line_covered,
                    )
                )
        for sourcefile_el in package_el.findall("sourcefile"):
            source_name = sourcefile_el.get("name", "")
            file_path = f"{package_name}/{source_name}" if package_name else source_name
            line_numbers = [int(line_el.get("nr", 0)) for line_el in sourcefile_el.findall("line")]
            if line_numbers:
                file_max_line[file_path] = max(line_numbers)

    return _with_end_lines(raw_methods, file_max_line)


def _with_end_lines(raw_methods: List[dict], file_max_line: Dict[str, int]) -> List[JacocoMethod]:
    by_file: Dict[str, List[dict]] = {}
    for method in raw_methods:
        by_file.setdefault(method["file"], []).append(method)

    methods = []
    for file_path, group in by_file.items():
        group_sorted = sorted(group, key=lambda m: m["line"])
        for index, method in enumerate(group_sorted):
            if index + 1 < len(group_sorted):
                end_line = max(method["line"], group_sorted[index + 1]["line"] - 1)
            else:
                end_line = max(method["line"], file_max_line.get(file_path, method["line"]))
            methods.append(
                JacocoMethod(
                    name=method["name"],
                    file=method["file"],
                    line=method["line"],
                    end_line=end_line,
                    complexity_missed=method["complexity_missed"],
                    complexity_covered=method["complexity_covered"],
                    line_missed=method["line_missed"],
                    line_covered=method["line_covered"],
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
                end_line=method.end_line,
                comp=comp,
                cov=_method_cov(method),
            )
        )
    return metrics
