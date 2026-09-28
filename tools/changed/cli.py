"""CLI: python3 -m tools.changed [--base main] [--paths P ...] [--field NAME]

Maps changed paths (default: `git diff --name-only <merge-base of base and HEAD>`)
to the units the incremental gate must check. Prints JSON, or one field as
space-separated values (for Makefile use; `everything` prints 1 or 0).
Exit codes: 0 ok, 2 usage or input error.
"""

import argparse
import dataclasses
import json
import os
import subprocess
import sys
from typing import List, Optional

from tools.archlint.config import ConfigError, parse_layers_config
from tools.changed.select import Selection, select

FIELDS = [f.name for f in dataclasses.fields(Selection)]


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python3 -m tools.changed")
    parser.add_argument("--base", default="main")
    parser.add_argument("--paths", nargs="*")
    parser.add_argument("--config", default="tools/archlint/layers.toml")
    parser.add_argument("--out", default="reports/changed.json")
    parser.add_argument("--field")
    return parser


def _git_names(*diff_args: str) -> List[str]:
    result = subprocess.run(
        ["git", "diff", "--name-only"] + list(diff_args),
        check=True, capture_output=True, text=True,
    )
    return result.stdout.split()


def git_changed_paths(base: str) -> List[str]:
    # Three-dot: diff from merge-base(base, HEAD), so main moving on is not "changed".
    # Uncommitted work counts too: gate-changed is run while developing.
    return sorted(set(_git_names(f"{base}...HEAD")) | set(_git_names("HEAD")))


def main(argv: Optional[List[str]] = None) -> int:
    try:
        args = build_arg_parser().parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2
    if args.field is not None and args.field not in FIELDS:
        print(f"error: unknown field {args.field!r}; choose from {', '.join(FIELDS)}", file=sys.stderr)
        return 2
    try:
        selection = _selection(args)
    except (OSError, ConfigError, subprocess.CalledProcessError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    _write_report(selection, args.out)
    print(_render(selection, args.field))
    return 0


def _selection(args) -> Selection:
    with open(args.config, encoding="utf-8") as handle:
        layers = parse_layers_config(handle.read()).layers
    paths = args.paths if args.paths is not None else git_changed_paths(args.base)
    return select(paths, layers)


def _write_report(selection: Selection, path: str) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(dataclasses.asdict(selection), handle, indent=2)


def _render(selection: Selection, field: Optional[str]) -> str:
    data = dataclasses.asdict(selection)
    if field is None:
        return json.dumps(data, indent=2)
    value = data[field]
    return ("1" if value else "0") if isinstance(value, bool) else " ".join(value)
