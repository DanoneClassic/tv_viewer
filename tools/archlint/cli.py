"""archlint CLI: `python3 -m tools.archlint --config layers.toml --root .`

Exit codes: 0 = no (non-excepted) violations, 1 = violations found,
2 = config/usage error.
"""

import argparse
import json
import os
import sys

from tools.archlint.config import ConfigError, parse_exceptions, parse_layers_config
from tools.archlint.report import build_violations, format_violation, to_json

REPORT_PATH = os.path.join("reports", "arch", "archlint.json")


def main(argv=None):
    args = _parse_args(argv)
    try:
        config, exceptions = _load_config(args.config)
    except (ConfigError, OSError) as error:
        print(f"archlint: {error}", file=sys.stderr)
        return 2

    violations = build_violations(args.root, config, exceptions)
    _print_report(violations)
    _write_json_report(args.root, violations)
    return 1 if any(not v.excepted for v in violations) else 0


def _parse_args(argv):
    parser = argparse.ArgumentParser(prog="archlint")
    parser.add_argument("--config", required=True, help="path to layers.toml")
    parser.add_argument("--root", required=True, help="project root to scan")
    return parser.parse_args(argv)


def _load_config(config_path):
    config = parse_layers_config(_read(config_path))
    exceptions_path = os.path.join(os.path.dirname(config_path), "exceptions.toml")
    exceptions = (
        parse_exceptions(_read(exceptions_path))
        if os.path.isfile(exceptions_path)
        else []
    )
    return config, exceptions


def _read(path):
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


def _print_report(violations):
    if not violations:
        print("archlint: no violations")
        return
    for violation in violations:
        print(format_violation(violation))


def _write_json_report(root, violations):
    report_path = os.path.join(root, REPORT_PATH)
    os.makedirs(os.path.dirname(report_path), exist_ok=True)
    with open(report_path, "w", encoding="utf-8") as handle:
        json.dump(to_json(violations), handle, indent=2)
        handle.write("\n")


if __name__ == "__main__":
    sys.exit(main())
