"""CLI: python3 -m tools.gate [--run | --from-reports] [--base main] [--root .]

Prints the verdict JSON, writes reports/gate/verdict.json.
Exit codes: 0 APPROVE, 1 REJECT, 2 usage or input error.
"""

import argparse
import json
import os
import subprocess
import sys
from typing import Callable, Dict, List, Optional

from tools.gate.builds import check_arch, check_crap, check_mutation, check_tests
from tools.gate.collect import collect_reports
from tools.gate.commits import LOG_FORMAT, check_format, check_tdd_order, parse_git_log
from tools.gate.diffscan import scan_added_lines
from tools.gate.verdict import Check, build_verdict

RUN_TARGETS = ["test-tools", "test-mac", "test-tv", "arch", "crap", "mutation"]
Git = Callable[[List[str]], str]
Runner = Callable[[List[str]], int]


def _default_git(args: List[str]) -> str:
    result = subprocess.run(["git"] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.decode("utf-8", errors="replace").strip() or "git failed")
    return result.stdout.decode("utf-8", errors="replace")


def _default_runner(command: List[str]) -> int:
    return subprocess.run(command, check=False).returncode


def _problems(problems: List[str]) -> Check:
    return Check("fail" if problems else "pass", problems)


def _git_checks(git: Git, base: str) -> Dict[str, Check]:
    merge_base = git(["merge-base", base, "HEAD"]).strip()
    commits = parse_git_log(git(["log", "--no-merges", "--reverse", f"--format={LOG_FORMAT}", f"{merge_base}..HEAD"]))
    diff = git(["diff", "-U0", merge_base, "HEAD"])
    return {
        "tdd_order": _problems(check_tdd_order(commits)),
        "commit_format": _problems(check_format(commits)),
        "disabled_tests": _problems(scan_added_lines(diff)),
    }


def _run_targets(root: str, runner: Runner) -> None:
    statuses = {}
    for target in RUN_TARGETS:
        print(f"gate: make {target}", file=sys.stderr)
        code = runner(["make", "-C", root, target])
        statuses[target] = code
    os.makedirs(os.path.join(root, "reports", "gate"), exist_ok=True)
    with open(os.path.join(root, "reports", "gate", "status.json"), "w", encoding="utf-8") as handle:
        json.dump(statuses, handle, indent=2, sort_keys=True)
        handle.write("\n")


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.gate")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--run", action="store_true", help="run make targets via the quiet wrappers first")
    mode.add_argument("--from-reports", action="store_true", help="only evaluate existing reports (default)")
    parser.add_argument("--base", default="main")
    parser.add_argument("--root", default=".")
    return parser


def main(argv: Optional[List[str]] = None, git: Git = _default_git, runner: Runner = _default_runner) -> int:
    try:
        args = build_arg_parser().parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2
    try:
        checks = _git_checks(git, args.base)
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    if args.run:
        _run_targets(args.root, runner)
    found = collect_reports(args.root)
    checks["tests"] = check_tests(found.test_logs, {k: v for k, v in found.statuses.items() if k.startswith("test-")})
    checks["arch"] = check_arch(found.statuses.get("arch"))
    checks["crap"] = check_crap(found.crap, found.statuses.get("crap"), args.run)
    checks["mutation"] = check_mutation(found.muter, found.pit, found.statuses.get("mutation"), args.run)
    verdict = build_verdict(checks)
    text = json.dumps(verdict, indent=2)
    _write(args.root, text)
    print(text)
    return 0 if verdict["verdict"] == "APPROVE" else 1


def _write(root: str, text: str) -> None:
    directory = os.path.join(root, "reports", "gate")
    os.makedirs(directory, exist_ok=True)
    with open(os.path.join(directory, "verdict.json"), "w", encoding="utf-8") as handle:
        handle.write(text + "\n")
