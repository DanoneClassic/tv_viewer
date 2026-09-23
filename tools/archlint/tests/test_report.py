"""Behaviour tests for building and formatting archlint violation reports."""

from tools.archlint.config import Exception_, Layer, LayersConfig
from tools.archlint.report import build_violations, format_violation, to_json


def _write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


domain = Layer(
    name="domain",
    paths=["mac/Sources/CastDomain"],
    modules=["CastDomain"],
    packages=[],
    allow=["Foundation"],
    allow_layers=[],
)
infrastructure = Layer(
    name="infrastructure",
    paths=["mac/Sources/CastInfrastructure"],
    modules=["CastInfrastructure"],
    packages=[],
    allow=["Foundation"],
    allow_layers=["domain"],
)
config = LayersConfig(layers=[domain, infrastructure], exclude=[])


def test_allowed_imports_produce_no_violations(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Foundation\n")
    violations = build_violations(str(tmp_path), config, exceptions=[])
    assert violations == []


def test_forbidden_external_import_is_a_violation(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    violations = build_violations(str(tmp_path), config, exceptions=[])
    assert len(violations) == 1
    v = violations[0]
    assert v.file == "mac/Sources/CastDomain/Foo.swift"
    assert v.line == 1
    assert v.layer == "domain"
    assert v.import_text == "Network"
    assert v.excepted is False


def test_forbidden_layer_import_is_a_violation(tmp_path):
    _write(
        tmp_path / "mac/Sources/CastDomain/Foo.swift",
        "import CastInfrastructure\n",
    )
    violations = build_violations(str(tmp_path), config, exceptions=[])
    assert len(violations) == 1
    assert violations[0].import_text == "CastInfrastructure"


def test_matching_exception_marks_violation_excepted(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    exceptions = [
        Exception_(
            file="mac/Sources/CastDomain/Foo.swift",
            import_pattern="Network",
            adr="ADR-007",
        )
    ]
    violations = build_violations(str(tmp_path), config, exceptions)
    assert len(violations) == 1
    assert violations[0].excepted is True
    assert violations[0].adr == "ADR-007"


def test_non_matching_exception_does_not_except_violation(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    exceptions = [
        Exception_(
            file="mac/Sources/CastDomain/Other.swift",
            import_pattern="Network",
            adr="ADR-007",
        )
    ]
    violations = build_violations(str(tmp_path), config, exceptions)
    assert violations[0].excepted is False


def test_format_violation_not_allowed():
    from tools.archlint.report import Violation

    v = Violation(
        file="mac/Sources/CastDomain/SenderSession.swift",
        line=3,
        layer="domain",
        import_text="Network",
        excepted=False,
        adr=None,
    )
    assert format_violation(v) == (
        "mac/Sources/CastDomain/SenderSession.swift:3 [domain] imports "
        "'Network' — not allowed"
    )


def test_format_violation_excepted():
    from tools.archlint.report import Violation

    v = Violation(
        file="mac/Sources/CastDomain/SenderSession.swift",
        line=3,
        layer="domain",
        import_text="Network",
        excepted=True,
        adr="ADR-007",
    )
    assert format_violation(v) == (
        "mac/Sources/CastDomain/SenderSession.swift:3 [domain] imports "
        "'Network' — excepted (ADR-007)"
    )


def test_to_json_serializes_violation_fields():
    from tools.archlint.report import Violation

    v = Violation(
        file="mac/Sources/CastDomain/Foo.swift",
        line=1,
        layer="domain",
        import_text="Network",
        excepted=False,
        adr=None,
    )
    data = to_json([v])
    assert data == [
        {
            "file": "mac/Sources/CastDomain/Foo.swift",
            "line": 1,
            "layer": "domain",
            "import": "Network",
            "excepted": False,
            "adr": None,
        }
    ]
