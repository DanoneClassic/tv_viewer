"""python3 -m tools.mergetask <branch> [--root .]

Merge a feature branch after gate approval.
Exit codes: 0 = success, 1 = gate REJECT or precondition violation, 2 = usage or input error.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from typing import Callable, List, Optional, Tuple

Git = Callable[[List[str]], str]
Runner = Callable[[List[str]], int]


def parse_branch_name(branch: str) -> Optional[Tuple[str, str]]:
    """Extract task id and title from branch name like 'feature/T1.2-media-header-codec'.

    Returns (task_id, title) or None if format is invalid.
    """
    match = re.match(r"^feature/(T\d+\.\d+)-(.+)$", branch)
    if not match:
        return None
    task_id = match.group(1)
    slug = match.group(2)
    title = slug.replace("-", " ")
    return (task_id, title)


def _default_git(args: List[str]) -> str:
    result = subprocess.run(["git"] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.decode("utf-8", errors="replace").strip() or "git failed")
    return result.stdout.decode("utf-8", errors="replace")


def _default_runner(command: List[str]) -> int:
    return subprocess.run(command, check=False).returncode


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.mergetask")
    parser.add_argument("branch", help="Branch name to merge (e.g. feature/T1.2-task-name)")
    parser.add_argument("--root", default=".", help="Project root")
    return parser


def main(argv: Optional[List[str]] = None, git: Git = _default_git, runner: Runner = _default_runner) -> int:
    try:
        args = build_arg_parser().parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2

    branch = args.branch
    root = args.root

    # Parse branch name
    parsed = parse_branch_name(branch)
    if parsed is None:
        print(f"error: unknown branch format: {branch}", file=sys.stderr)
        return 1
    task_id, title = parsed

    # Check preconditions
    try:
        current_branch = git(["rev-parse", "--abbrev-ref", "HEAD"]).strip()
        if current_branch != "main":
            print(f"error: not on main (currently on {current_branch})", file=sys.stderr)
            return 1

        dirty = git(["status", "--porcelain"]).strip()
        if dirty:
            print("error: working tree is dirty", file=sys.stderr)
            return 1
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    # The gate must judge the branch, not main, so check it out for the run.
    verdict_path = os.path.join(root, "reports", "gate", "verdict.json")
    try:
        git(["checkout", branch])
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    try:
        gate_result = runner(["python3", "-m", "tools.gate", "--run", "--base", "main", "--root", root])
    finally:
        try:
            git(["checkout", "main"])
        except RuntimeError as exc:
            print(f"error: could not return to main: {exc}", file=sys.stderr)
            return 2
    if gate_result not in (0, 1):
        print(f"error: gate crashed (exit {gate_result}); not merging", file=sys.stderr)
        return 2

    try:
        with open(verdict_path, encoding="utf-8") as f:
            verdict = json.load(f)
    except (OSError, json.JSONDecodeError):
        print(f"error: could not read gate verdict from {verdict_path}", file=sys.stderr)
        return 2

    if gate_result != 0 or verdict.get("verdict") != "APPROVE":
        print(json.dumps(verdict, indent=2))
        return 1

    # Gate approved: perform merge
    merge_message = f"merge: {task_id} {title}"
    try:
        git(["merge", "--no-ff", branch, "-m", merge_message])
        git(["branch", "-d", branch])
    except RuntimeError as exc:
        print(f"error: merge failed: {exc}", file=sys.stderr)
        try:
            git(["merge", "--abort"])
        except RuntimeError:
            pass  # nothing to abort when the merge never started
        return 1

    # Regenerate tasks.yaml
    plan_result = runner(["python3", "-m", "tools.plan", "sync", "--root", root])

    # Print summary (≤8 lines)
    print(f"✓ Merged {task_id}: {title}")
    print(f"✓ Branch deleted")
    if plan_result == 0:
        print("✓ tasks.yaml regenerated")
    else:
        print("⚠ tasks.yaml regeneration had issues (review manually)")

    return 0
