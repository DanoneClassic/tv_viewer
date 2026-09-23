"""Swift adapter: lizard (cyclomatic complexity) + llvm-cov codecov JSON (line coverage).

The two are joined by file + line span: a lizard function's coverage is the
fraction of its source lines that fall inside an *executed* llvm-cov region
(execution count > 0). llvm-cov regions nest (a function-body region
contains branch regions, which contain narrower regions for each arm), so
for each line we pick the smallest (most specific) enclosing region and use
its execution count - the same "innermost region wins" rule llvm-cov itself
uses to derive per-line counts from regions.
"""

import csv
import io
import json
from dataclasses import dataclass
from typing import List, Sequence, Tuple

from tools.crap.model import FunctionMetric

TEST_PATH_MARKERS = ("/Tests/", "Tests.swift", "Test.swift", "/.build/")


@dataclass(frozen=True)
class LizardFunction:
    file: str
    function: str
    comp: float
    start_line: int
    end_line: int


@dataclass(frozen=True)
class CodecovFunction:
    name: str
    filenames: Tuple[str, ...]
    regions: Tuple[tuple, ...]


def _is_test_source(file: str) -> bool:
    return any(marker in file for marker in TEST_PATH_MARKERS)


def parse_lizard_csv(text: str) -> List[LizardFunction]:
    functions = []
    reader = csv.reader(io.StringIO(text))
    for row in reader:
        if not row:
            continue
        file_name = row[6]
        if _is_test_source(file_name):
            continue
        functions.append(
            LizardFunction(
                file=file_name,
                function=row[7],
                comp=float(row[1]),
                start_line=int(row[9]),
                end_line=int(row[10]),
            )
        )
    return functions


def parse_codecov_json(text: str) -> List[CodecovFunction]:
    data = json.loads(text)
    functions = []
    for entry in data["data"]:
        for func in entry.get("functions", []):
            functions.append(
                CodecovFunction(
                    name=func["name"],
                    filenames=tuple(func["filenames"]),
                    regions=tuple(tuple(r) for r in func["regions"]),
                )
            )
    return functions


def line_coverage_for_span(regions: Sequence[tuple], start_line: int, end_line: int) -> float:
    """Fraction of lines in [start_line, end_line] covered by an executed region.

    For each line, the covering region is the one with the smallest line
    span among those that contain it (llvm-cov's nesting rule); a line
    counts as covered when that region's execution count is > 0.
    """
    total = end_line - start_line + 1
    if total <= 0:
        return 0.0
    covered = 0
    for line in range(start_line, end_line + 1):
        if _line_is_covered(regions, line):
            covered += 1
    return covered / total


def _line_is_covered(regions: Sequence[tuple], line: int) -> bool:
    containing = [r for r in regions if _region_contains_line(r, line)]
    if not containing:
        return False
    smallest = min(containing, key=lambda r: r[2] - r[0])
    return smallest[4] > 0


def _region_contains_line(region: tuple, line: int) -> bool:
    return region[0] <= line <= region[2]


def metrics_from_lizard_and_codecov(lizard_csv_text: str, codecov_json_text: str) -> List[FunctionMetric]:
    lizard_functions = parse_lizard_csv(lizard_csv_text)
    codecov_functions = parse_codecov_json(codecov_json_text)
    metrics = []
    for lf in lizard_functions:
        regions = _regions_for_file(codecov_functions, lf.file, lf.start_line, lf.end_line)
        cov = line_coverage_for_span(regions, lf.start_line, lf.end_line)
        metrics.append(
            FunctionMetric(
                file=lf.file,
                function=lf.function,
                start_line=lf.start_line,
                end_line=lf.end_line,
                comp=lf.comp,
                cov=cov,
            )
        )
    return metrics


def _regions_for_file(codecov_functions, file: str, start_line: int, end_line: int) -> List[tuple]:
    regions = []
    for cf in codecov_functions:
        if _covers_file(cf, file):
            regions.extend(_overlapping_regions(cf.regions, start_line, end_line))
    return regions


def _covers_file(cf: "CodecovFunction", file: str) -> bool:
    return any(_same_file(file, name) for name in cf.filenames)


def _overlapping_regions(regions: Sequence[tuple], start_line: int, end_line: int) -> List[tuple]:
    return [r for r in regions if _spans_overlap(r[0], r[2], start_line, end_line)]


def _spans_overlap(a_start: int, a_end: int, b_start: int, b_end: int) -> bool:
    return a_start <= b_end and b_start <= a_end


def _same_file(a: str, b: str) -> bool:
    if a == b:
        return True
    return a.endswith(b) or b.endswith(a)
