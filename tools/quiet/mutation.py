"""Print surviving mutants as `file:line mutator` lines from Muter (plain) or PIT (XML) reports.

Usage: python3 -m tools.quiet.mutation --format {muter,pit} FILE_OR_GLOB...
Exit codes: 0 ok, 2 usage/input error.
"""

import argparse
import glob
import re
import sys
import xml.etree.ElementTree as ET
from typing import List, Optional

_MUTER_ROW = re.compile(r"^(\S+\.swift:\d+)\s+(\w+)\s+mutant survived\s*$", re.MULTILINE)
_PIT_SURVIVING = {"SURVIVED", "NO_COVERAGE"}


def survivors_from_muter(text: str) -> List[str]:
    return [f"{m.group(1)} {m.group(2)}" for m in _MUTER_ROW.finditer(text)]


def survivors_from_pit(xml_text: str) -> List[str]:
    return [
        _pit_line(mutation)
        for mutation in ET.fromstring(xml_text).iter("mutation")
        if mutation.get("status") in _PIT_SURVIVING
    ]


def _pit_line(mutation) -> str:
    source = mutation.findtext("sourceFile", "")
    package = mutation.findtext("mutatedClass", "").rpartition(".")[0]
    path = f"{package.replace('.', '/')}/{source}" if package else source
    mutator = mutation.findtext("mutator", "").rsplit(".", 1)[-1]
    return f"{path}:{mutation.findtext('lineNumber', '0')} {mutator}"


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(prog="python3 -m tools.quiet.mutation")
    parser.add_argument("--format", required=True, choices=["muter", "pit"])
    parser.add_argument("paths", nargs="+")
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 2
    convert = survivors_from_muter if args.format == "muter" else survivors_from_pit
    for pattern in args.paths:
        matches = sorted(glob.glob(pattern))
        if not matches and not glob.has_magic(pattern):
            print(f"error: {pattern!r} not found", file=sys.stderr)
            return 2
        for path in matches:
            with open(path, "r", encoding="utf-8") as handle:
                for line in convert(handle.read()):
                    print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
