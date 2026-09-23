"""CLI: python3 -m tools.crap {swift,kotlin} ...

Exit codes: 0 ok, 1 a CRAP threshold was violated, 2 usage or input error.
"""

import argparse
import glob
import os
import subprocess
import sys
from typing import List, Optional

from tools.crap.allowlist import Allowlist
from tools.crap.changed import git_changed_lines
from tools.crap.kotlin_adapter import metrics_from_jacoco_xml
from tools.crap.report import evaluate, has_violations, write_json, write_md
from tools.crap.swift_adapter import metrics_from_lizard_and_codecov


class UsageError(Exception):
    """An input/usage problem that should exit with code 2."""


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.crap")
    subparsers = parser.add_subparsers(dest="command", required=True)

    common = dict(add_help=False)

    swift_parser = subparsers.add_parser("swift", parents=[], **common)
    swift_parser.add_argument("--package", required=True)
    swift_parser.add_argument("--out", required=True)
    swift_parser.add_argument("--codecov-json")
    _add_gate_args(swift_parser)

    kotlin_parser = subparsers.add_parser("kotlin", parents=[], **common)
    kotlin_parser.add_argument("--jacoco-glob", required=True)
    kotlin_parser.add_argument("--out", required=True)
    _add_gate_args(kotlin_parser)

    return parser


def _add_gate_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--max", type=float, default=30)
    parser.add_argument("--max-changed", type=float, default=15)
    parser.add_argument("--changed-since")
    parser.add_argument("--allowlist")


def main(argv: Optional[List[str]] = None) -> int:
    args = _parse_args(build_arg_parser(), argv)
    if isinstance(args, int):
        return args

    try:
        rows = _evaluate_args(args)
    except UsageError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    _write_reports(rows, args)
    _print_summary(rows, args.max, args.max_changed)
    return 1 if has_violations(rows) else 0


def _parse_args(parser: argparse.ArgumentParser, argv):
    try:
        return parser.parse_args(argv)
    except SystemExit as exc:
        # argparse exits with code 2 on its own for bad usage; keep that.
        return exc.code if isinstance(exc.code, int) else 2


def _evaluate_args(args):
    metrics = _swift_metrics(args) if args.command == "swift" else _kotlin_metrics(args)
    allowlist = Allowlist.from_file(args.allowlist) if args.allowlist else Allowlist.empty()
    changed_lines = git_changed_lines(args.changed_since, cwd=os.getcwd()) if args.changed_since else {}
    return evaluate(
        metrics,
        allowlist=allowlist,
        max_score=args.max,
        max_changed=args.max_changed,
        changed_lines=changed_lines,
    )


def _write_reports(rows, args) -> None:
    write_json(rows, os.path.join(args.out, "crap.json"))
    write_md(rows, os.path.join(args.out, "crap.md"), max_score=args.max, max_changed=args.max_changed)


def _swift_metrics(args) -> list:
    sources_dir = os.path.join(args.package, "Sources")
    if not os.path.isdir(sources_dir):
        raise UsageError(f"no Sources directory under package {args.package!r}")
    lizard_csv = _run_lizard(sources_dir)
    codecov_json = _codecov_json_text(args)
    return metrics_from_lizard_and_codecov(lizard_csv, codecov_json)


def _run_lizard(sources_dir: str) -> str:
    result = subprocess.run(
        [sys.executable, "-m", "lizard", "--csv", sources_dir],
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout


def _codecov_json_text(args) -> str:
    path = args.codecov_json or _discover_codecov_path(args.package)
    if not os.path.isfile(path):
        raise UsageError(f"codecov JSON not found at {path!r}")
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


def _discover_codecov_path(package_dir: str) -> str:
    result = subprocess.run(
        ["swift", "test", "--show-codecov-path"],
        cwd=package_dir,
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip().splitlines()[-1]


def _kotlin_metrics(args) -> list:
    paths = sorted(glob.glob(args.jacoco_glob))
    if not paths:
        raise UsageError(f"no JaCoCo reports matched {args.jacoco_glob!r}")
    metrics = []
    for path in paths:
        with open(path, "r", encoding="utf-8") as handle:
            metrics.extend(metrics_from_jacoco_xml(handle.read()))
    return metrics


def _print_summary(rows, max_score, max_changed) -> None:
    violations = [row for row in rows if row.violates]
    print(f"CRAP: {len(rows)} function(s), {len(violations)} violation(s) (max={max_score:g}, max-changed={max_changed:g})")
    for row in violations:
        print(f"  {row.crap:.1f}  {row.file}:{row.line}  {row.function}  (comp={row.comp:g}, cov={row.cov:.0%})")
