"""CLI: python3 -m tools.quiet --name N --parser {pytest,swift,gradle} [--junit-glob G] -- CMD...

Runs CMD, stores the full output in <reports-dir>/<N>.log, prints one summary line and
exits with CMD's exit code (2 for usage problems).
"""

import argparse
import glob
import os
import subprocess
import sys
import xml.etree.ElementTree as ET
from dataclasses import replace
from typing import List, Optional, Tuple

from tools.quiet.parsers import PARSERS
from tools.quiet.summary import Summary, format_line


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.quiet")
    parser.add_argument("--name", required=True)
    parser.add_argument("--parser", required=True, choices=sorted(PARSERS))
    parser.add_argument("--reports-dir", default="reports")
    parser.add_argument("--junit-glob")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    return parser


def main(argv: Optional[List[str]] = None) -> int:
    try:
        args = build_arg_parser().parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        print("error: no command given after --", file=sys.stderr)
        return 2
    try:
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    except OSError as exc:
        print(f"error: cannot run {command[0]!r}: {exc}", file=sys.stderr)
        return 2
    text = result.stdout.decode("utf-8", errors="replace")
    _write_log(args.reports_dir, args.name, text)
    summary = PARSERS[args.parser](text)
    if args.junit_glob:
        summary = _with_junit(summary, args.junit_glob)
    print(format_line(summary, result.returncode, text))
    return result.returncode


def _write_log(reports_dir: str, name: str, text: str) -> None:
    os.makedirs(reports_dir, exist_ok=True)
    with open(os.path.join(reports_dir, f"{name}.log"), "w", encoding="utf-8") as handle:
        handle.write(text)


def count_junit_tests(pattern: str) -> int:
    total = 0
    for path in glob.glob(pattern):
        total += int(ET.parse(path).getroot().get("tests", "0"))
    return total


def _with_junit(summary: Summary, pattern: str) -> Summary:
    # `gradlew --quiet` prints no per-test FAILED lines, so the XML is the only source of names.
    summary = replace(summary, passed=count_junit_tests(pattern))
    failures = junit_failures(pattern)
    if not failures:
        return summary
    name, error = failures[0]
    return replace(summary, failed=len(failures), first_name=name, first_error=error)


def junit_failures(pattern: str) -> List[Tuple[str, str]]:
    failures = []
    for path in sorted(glob.glob(pattern)):
        for case in ET.parse(path).getroot().iter("testcase"):
            problem = case.find("failure")
            if problem is None:
                problem = case.find("error")
            if problem is not None:
                message = " ".join((problem.get("message") or "").split())
                failures.append((f"{case.get('classname')}.{case.get('name')}", _drop_type(message)))
    return failures


def _drop_type(message: str) -> str:
    head, sep, rest = message.partition(": ")
    return rest if sep and "." in head and " " not in head else message
