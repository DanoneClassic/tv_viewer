"""Build and render archlint's violation report."""

import fnmatch
import os
from collections import namedtuple

from tools.archlint.checker import is_import_allowed
from tools.archlint.scanner import iter_import_lines, iter_source_files

Violation = namedtuple(
    "Violation", ["file", "line", "layer", "import_text", "excepted", "adr"]
)


def build_violations(root, config, exceptions):
    """Scan every layer's files and return disallowed imports as Violations."""
    violations = []
    for layer in config.layers:
        for rel_file in iter_source_files(root, layer, config.exclude):
            violations.extend(_check_file(root, rel_file, layer, config, exceptions))
    return violations


def _check_file(root, rel_file, layer, config, exceptions):
    abs_file = os.path.join(root, rel_file)
    for line_number, import_text in iter_import_lines(abs_file):
        if is_import_allowed(layer, config.layers, import_text):
            continue
        yield _make_violation(rel_file, line_number, layer, import_text, exceptions)


def _make_violation(rel_file, line_number, layer, import_text, exceptions):
    exception = _find_exception(exceptions, rel_file, import_text)
    return Violation(
        file=rel_file,
        line=line_number,
        layer=layer.name,
        import_text=import_text,
        excepted=exception is not None,
        adr=exception.adr if exception else None,
    )


def _find_exception(exceptions, rel_file, import_text):
    for exception in exceptions:
        if fnmatch.fnmatch(rel_file, exception.file) and fnmatch.fnmatch(
            import_text, exception.import_pattern
        ):
            return exception
    return None


def format_violation(violation):
    """Render a Violation as the human-readable report line."""
    location = f"{violation.file}:{violation.line} [{violation.layer}]"
    if violation.excepted:
        return f"{location} imports '{violation.import_text}' — excepted ({violation.adr})"
    return f"{location} imports '{violation.import_text}' — not allowed"


def to_json(violations):
    """Render violations as JSON-serializable dicts."""
    return [
        {
            "file": v.file,
            "line": v.line,
            "layer": v.layer,
            "import": v.import_text,
            "excepted": v.excepted,
            "adr": v.adr,
        }
        for v in violations
    ]
