"""Behaviour tests for loading and validating archlint's config files."""

import pytest

from tools.archlint.config import ConfigError, parse_exceptions, parse_layers_config


def test_parses_layer_name_and_paths():
    text = (
        "[[layer]]\n"
        'name = "domain"\n'
        'paths = ["mac/Sources/CastDomain", "tv/domain/src/main"]\n'
    )
    config = parse_layers_config(text)
    assert len(config.layers) == 1
    assert config.layers[0].name == "domain"
    assert config.layers[0].paths == ["mac/Sources/CastDomain", "tv/domain/src/main"]


def test_parses_modules_packages_allow_and_allow_layers():
    text = (
        "[[layer]]\n"
        'name = "infrastructure"\n'
        'paths = ["mac/Sources/CastInfrastructure"]\n'
        'modules = ["CastInfrastructure"]\n'
        'packages = ["dev.tvcast.platform"]\n'
        'allow = ["Foundation", "Network"]\n'
        'allow_layers = ["domain", "protocol"]\n'
    )
    config = parse_layers_config(text)
    layer = config.layers[0]
    assert layer.modules == ["CastInfrastructure"]
    assert layer.packages == ["dev.tvcast.platform"]
    assert layer.allow == ["Foundation", "Network"]
    assert layer.allow_layers == ["domain", "protocol"]


def test_missing_fields_default_to_empty_lists():
    text = '[[layer]]\nname = "domain"\n'
    layer = parse_layers_config(text).layers[0]
    assert layer.paths == []
    assert layer.modules == []
    assert layer.packages == []
    assert layer.allow == []
    assert layer.allow_layers == []


def test_layer_without_name_is_a_config_error():
    text = '[[layer]]\npaths = ["x"]\n'
    with pytest.raises(ConfigError):
        parse_layers_config(text)


def test_top_level_exclude_globs_are_parsed():
    text = (
        'exclude = ["**/Tests/**", "**/src/test/**"]\n'
        "[[layer]]\n"
        'name = "domain"\n'
    )
    config = parse_layers_config(text)
    assert config.exclude == ["**/Tests/**", "**/src/test/**"]


def test_exclude_defaults_to_builtin_test_dir_globs_when_absent():
    text = '[[layer]]\nname = "domain"\n'
    config = parse_layers_config(text)
    assert "**/Tests/**" in config.exclude
    assert "**/src/test/**" in config.exclude
    assert "**/src/androidTest/**" in config.exclude


def test_config_with_no_layers_is_a_config_error():
    with pytest.raises(ConfigError):
        parse_layers_config("exclude = []\n")


def test_parses_exceptions_with_adr():
    text = (
        "[[exception]]\n"
        'file = "mac/Sources/CastDomain/Legacy.swift"\n'
        'import = "Network"\n'
        'adr = "ADR-007"\n'
    )
    exceptions = parse_exceptions(text)
    assert len(exceptions) == 1
    assert exceptions[0].file == "mac/Sources/CastDomain/Legacy.swift"
    assert exceptions[0].import_pattern == "Network"
    assert exceptions[0].adr == "ADR-007"


def test_exception_without_adr_is_a_config_error():
    text = (
        "[[exception]]\n"
        'file = "mac/Sources/CastDomain/Legacy.swift"\n'
        'import = "Network"\n'
    )
    with pytest.raises(ConfigError):
        parse_exceptions(text)


def test_empty_exceptions_document_yields_empty_list():
    assert parse_exceptions("") == []
