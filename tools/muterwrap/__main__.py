"""CLI: python3 -m tools.muterwrap --report R --not-applied N [--verified EQUIVALENT_MD] --out DIR

Exit codes: 0 = summary written, 2 = missing or unusable report.
"""
import argparse
import json
import sys
from pathlib import Path

from tools.muterwrap.summary import render, summarize


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(prog="muterwrap")
    parser.add_argument("--report", type=Path, required=True, help="Muter plain report")
    parser.add_argument("--not-applied", type=Path, required=True,
                        help="ids recorded by mac/scripts/muter-test.sh (may be absent)")
    parser.add_argument("--verified", type=Path,
                        help="reports/mutation/equivalent.md: ids verified by hand (may be absent)")
    parser.add_argument("--out", type=Path, required=True, help="directory for summary.json")
    args = parser.parse_args(argv)

    if not args.report.is_file():
        print(f"muterwrap: report not found: {args.report}", file=sys.stderr)
        return 2
    not_applied = args.not_applied.read_text().split() if args.not_applied.is_file() else []
    verified = args.verified.read_text() if args.verified and args.verified.is_file() else ""
    try:
        summary = summarize(args.report.read_text(), not_applied, verified)
    except ValueError as error:
        print(f"muterwrap: unusable report {args.report}: {error}", file=sys.stderr)
        return 2

    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(render(summary))
    return 0


if __name__ == "__main__":
    sys.exit(main())
