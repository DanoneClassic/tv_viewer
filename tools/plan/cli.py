"""python3 -m tools.plan {sync,check,next,brief ID} [--root .]

Exit codes: 0 = ok, 1 = tasks.yaml out of sync, 2 = usage or input error.
tasks.yaml is JSON (a YAML subset) so no YAML dependency is needed.
"""

import argparse
import json
import os
import subprocess
import sys

from tools.plan.brief import build_brief
from tools.plan.parser import parse_plan
from tools.plan.status import apply_status, merged_ids, model_for, next_ready


def main(argv=None, git=None):
    args = _parse_args(argv)
    git = git or _git(args.root)
    try:
        plan = _read(os.path.join(args.root, "docs", "plan.md"))
    except OSError as error:
        print("plan: %s" % error, file=sys.stderr)
        return 2
    tasks = parse_plan(plan)
    handler = {"sync": _sync, "check": _check, "next": _next, "brief": _brief}
    return handler[args.command](args, tasks, git)


def _parse_args(argv):
    parser = argparse.ArgumentParser(prog="plan")
    parser.add_argument("--root", default=".")
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("sync", "check", "next"):
        sub.add_parser(name)
    sub.add_parser("brief").add_argument("id")
    return parser.parse_args(argv)


def _git(root):
    def run(args):
        cmd = ["git", "-C", root] + (
            ["log", "--merges", "--format=%s"] if args[0] == "log" else ["tag"])
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, check=True).stdout
        except (OSError, subprocess.CalledProcessError):
            return []
        return out.splitlines()
    return run


def _read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def _public(task):
    return {k: v for k, v in task.items() if k != "raw"}


def _with_status(tasks, git, root):
    return apply_status(tasks, merged_ids(git(["log"])), set(git(["tag"])),
                        _backfill(root))


def _backfill(root):
    """Task ids merged without a `merge: T…` subject, listed in docs/done.txt."""
    try:
        lines = _read(os.path.join(root, "docs", "done.txt")).splitlines()
    except OSError:
        return set()
    return {l.strip() for l in lines if l.strip() and not l.startswith("#")}


def _tasks_path(args):
    return os.path.join(args.root, "docs", "tasks.yaml")


def _sync(args, tasks, git):
    payload = {"tasks": [_public(t) for t in _with_status(tasks, git, args.root)]}
    with open(_tasks_path(args), "w", encoding="utf-8") as handle:
        json.dump(payload, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    print("plan: wrote %s (%d tasks)" % (_tasks_path(args), len(tasks)))
    return 0


def _check(args, tasks, git):
    try:
        stored = json.loads(_read(_tasks_path(args)))["tasks"]
    except (OSError, ValueError, KeyError):
        print("plan: docs/tasks.yaml missing or unreadable; run `make tasks`", file=sys.stderr)
        return 1
    expected = [_public(t) for t in tasks]
    if _without_status(stored) != _without_status(expected):
        print("plan: docs/tasks.yaml is out of sync with docs/plan.md; run `make tasks`",
              file=sys.stderr)
        return 1
    print("plan: tasks.yaml in sync")
    return 0


def _without_status(tasks):
    return [{k: v for k, v in t.items() if k != "status"} for t in tasks]


def _next(args, tasks, git):
    task = next_ready(_with_status(tasks, git, args.root))
    if task is None:
        print("plan: no ready task")
    else:
        print(task["id"], task["agent"], task["tier"] or "-", model_for(task["tier"]))
    return 0


def _brief(args, tasks, git):
    task = next((t for t in tasks if t["id"] == args.id), None)
    if task is None:
        print("plan: unknown task id %s" % args.id, file=sys.stderr)
        return 2
    protocol = os.path.join(args.root, "docs", "protocol.md")
    text = _read(protocol) if os.path.isfile(protocol) else ""
    out_dir = os.path.join(args.root, ".agents", "briefs")
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, args.id + ".md")
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(build_brief(task, text))
    print("plan: wrote %s" % path)
    return 0
