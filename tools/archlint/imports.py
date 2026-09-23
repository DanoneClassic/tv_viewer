"""Extract the imported module/package identity from a single source line.

Swift identity is the module name: `import X`, `@testable import X`,
`@preconcurrency import X`, and `import struct|class|enum|protocol X.Y`
all resolve to module `X`.

Kotlin identity is the full dotted import path with any `as alias`
dropped: `import a.b.C`, `import a.b.*`, and `import a.b.C as D` resolve
to `a.b.C` / `a.b.*` / `a.b.C` respectively. The checker later matches
this path against layer packages and allow-patterns by dot-boundary
prefix, so no further splitting happens here.
"""

import re

_SWIFT_IMPORT = re.compile(
    r"^\s*(?:@\w+\s+)*"
    r"import\s+"
    r"(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?"
    r"([A-Za-z_][A-Za-z0-9_]*)"
)

_KOTLIN_IMPORT = re.compile(
    r"^\s*import\s+"
    r"([A-Za-z_][A-Za-z0-9_.]*(?:\.\*)?)"
    r"(?:\s+as\s+\w+)?\s*$"
)


def extract_swift_import(line):
    """Return the imported module name, or None if `line` is not an import."""
    match = _SWIFT_IMPORT.match(line)
    return match.group(1) if match else None


def extract_kotlin_import(line):
    """Return the imported dotted path, or None if `line` is not an import."""
    match = _KOTLIN_IMPORT.match(line)
    return match.group(1) if match else None
