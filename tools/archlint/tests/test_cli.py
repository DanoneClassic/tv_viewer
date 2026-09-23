"""End-to-end behaviour tests for the archlint CLI."""

import json

from tools.archlint.cli import main

LAYERS_TOML = """
[[layer]]
name = "domain"
paths = ["mac/Sources/CastDomain"]
modules = ["CastDomain"]
allow = ["Foundation"]

[[layer]]
name = "infrastructure"
paths = ["mac/Sources/CastInfrastructure"]
modules = ["CastInfrastructure"]
allow = ["Foundation", "Network"]
allow_layers = ["domain"]
"""


def _write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def _config(tmp_path, text=LAYERS_TOML):
    config_path = tmp_path / "archlint" / "layers.toml"
    _write(config_path, text)
    return config_path


def test_exit_code_zero_when_no_violations(tmp_path, capsys):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Foundation\n")
    config_path = _config(tmp_path)
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    assert code == 0
    assert "no violations" in capsys.readouterr().out


def test_exit_code_one_when_violations_found(tmp_path, capsys):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    config_path = _config(tmp_path)
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    out = capsys.readouterr().out
    assert code == 1
    assert "Foo.swift:1 [domain] imports 'Network' — not allowed" in out


def test_exit_code_two_on_missing_config_file(tmp_path, capsys):
    code = main(
        ["--config", str(tmp_path / "does-not-exist.toml"), "--root", str(tmp_path)]
    )
    assert code == 2
    assert capsys.readouterr().err != ""


def test_exit_code_two_on_exception_without_adr(tmp_path, capsys):
    config_path = _config(tmp_path)
    _write(
        config_path.parent / "exceptions.toml",
        '[[exception]]\nfile = "x.swift"\nimport = "Network"\n',
    )
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    assert code == 2
    assert capsys.readouterr().err != ""


def test_excepted_violation_does_not_fail_the_build(tmp_path, capsys):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    config_path = _config(tmp_path)
    _write(
        config_path.parent / "exceptions.toml",
        (
            "[[exception]]\n"
            'file = "mac/Sources/CastDomain/Foo.swift"\n'
            'import = "Network"\n'
            'adr = "ADR-007"\n'
        ),
    )
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    out = capsys.readouterr().out
    assert code == 0
    assert "excepted (ADR-007)" in out


def test_writes_json_report_to_reports_arch(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Network\n")
    config_path = _config(tmp_path)
    main(["--config", str(config_path), "--root", str(tmp_path)])
    report_path = tmp_path / "reports" / "arch" / "archlint.json"
    assert report_path.is_file()
    data = json.loads(report_path.read_text())
    assert data[0]["import"] == "Network"
    assert data[0]["excepted"] is False


def test_nonexistent_layer_paths_are_not_an_error(tmp_path, capsys):
    config_path = _config(tmp_path)
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    assert code == 0


def test_allowed_layer_import_is_not_a_violation(tmp_path, capsys):
    _write(
        tmp_path / "mac/Sources/CastInfrastructure/Foo.swift",
        "import CastDomain\n",
    )
    config_path = _config(tmp_path)
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    assert code == 0


def test_forbidden_layer_import_is_reported(tmp_path, capsys):
    _write(
        tmp_path / "mac/Sources/CastDomain/Foo.swift",
        "import CastInfrastructure\n",
    )
    config_path = _config(tmp_path)
    code = main(["--config", str(config_path), "--root", str(tmp_path)])
    out = capsys.readouterr().out
    assert code == 1
    assert "[domain] imports 'CastInfrastructure' — not allowed" in out
