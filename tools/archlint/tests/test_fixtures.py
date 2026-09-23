"""End-to-end coverage against real fixture mini-trees.

Unlike the other test modules (which synthesize files under `tmp_path`
for speed and locality), these tests exercise archlint against
checked-in fixture project trees under `tools/archlint/tests/fixtures/`,
matching the required-coverage list from the task: allowed/forbidden
external imports, allowed/forbidden layer imports, the wildcard
boundary, @testable import, import struct, a Kotlin `as`-alias import,
excluded test directories, exceptions with and without an adr, and
the CLI's exit codes.
"""

import os
import shutil

import pytest

from tools.archlint.cli import main
from tools.archlint.config import parse_exceptions, parse_layers_config

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")
BASIC_PROJECT = os.path.join(FIXTURES, "basic_project")
MISSING_ADR_PROJECT = os.path.join(FIXTURES, "missing_adr_project")


@pytest.fixture
def basic_project(tmp_path):
    """A writable copy of the basic_project fixture (the CLI writes a
    JSON report under it, so tests must not mutate the checked-in
    fixture tree itself)."""
    dest = tmp_path / "basic_project"
    shutil.copytree(BASIC_PROJECT, dest)
    return str(dest)


@pytest.fixture
def basic_config(basic_project):
    return os.path.join(basic_project, "archlint", "layers.toml")


def _run(config_path, root):
    return main(["--config", config_path, "--root", root])


def _output_lines(config_path, root, capsys):
    _run(config_path, root)
    return capsys.readouterr().out.splitlines()


def test_basic_project_exits_one_for_real_violations(basic_config, basic_project, capsys):
    code = _run(basic_config, basic_project)
    assert code == 1


def test_allowed_external_import_produces_no_line(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("AllowedExternal" in line for line in lines)


def test_forbidden_external_import_is_excepted_with_adr(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert any(
        "ForbiddenExternal.swift:1 [domain] imports 'Network' — excepted (ADR-099)"
        in line
        for line in lines
    )


def test_allowed_layer_import_produces_no_line(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("AllowedLayer" in line for line in lines)


def test_forbidden_layer_import_domain_to_infrastructure_is_reported(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert any(
        "ForbiddenLayer.swift:1 [domain] imports 'CastInfrastructure' — not allowed"
        in line
        for line in lines
    )


def test_wildcard_boundary_forbids_kotlinx_under_kotlin_star(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert any(
        "WildcardBoundary.kt:6 [domain] imports 'kotlinx.coroutines.flow.Flow' "
        "— not allowed" in line
        for line in lines
    )


def test_testable_import_of_own_module_produces_no_line(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("TestableImport" in line for line in lines)


def test_import_struct_of_allowed_external_produces_no_line(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("StructImport" in line for line in lines)


def test_kotlin_alias_import_of_own_package_produces_no_line(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("KotlinAlias" in line for line in lines)


def test_excluded_tests_directory_is_never_scanned(basic_config, basic_project, capsys):
    lines = _output_lines(basic_config, basic_project, capsys)
    assert not any("ExcludedTest" in line for line in lines)


def test_exceptions_without_adr_is_a_config_error_exit_two(capsys):
    config_path = os.path.join(MISSING_ADR_PROJECT, "archlint", "layers.toml")
    code = _run(config_path, MISSING_ADR_PROJECT)
    assert code == 2
    assert "adr" in capsys.readouterr().err


def test_fixture_exceptions_file_loads_and_requires_adr():
    with open(os.path.join(BASIC_PROJECT, "archlint", "exceptions.toml")) as handle:
        exceptions = parse_exceptions(handle.read())
    assert exceptions[0].adr == "ADR-099"


def test_fixture_layers_file_parses_two_layers():
    with open(os.path.join(BASIC_PROJECT, "archlint", "layers.toml")) as handle:
        config = parse_layers_config(handle.read())
    assert [layer.name for layer in config.layers] == ["domain", "infrastructure"]
