"""The real tools/archlint/layers.toml matches docs/architecture.md
and passes cleanly against this repo (mac/ and tv/ are not scaffolded
yet, so this is a no-op scan that must still exit 0)."""

import os

from tools.archlint.cli import main
from tools.archlint.config import parse_layers_config

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
CONFIG_PATH = os.path.join(REPO_ROOT, "tools", "archlint", "layers.toml")


def _load():
    with open(CONFIG_PATH, "r", encoding="utf-8") as handle:
        return parse_layers_config(handle.read())


def test_declares_all_six_layers_in_dependency_order():
    config = _load()
    names = [layer.name for layer in config.layers]
    assert names == [
        "domain",
        "protocol",
        "transport",
        "infrastructure",
        "presentation",
        "app",
    ]


def test_domain_layer_has_no_allow_layers_and_pure_allow_list():
    layer = {l.name: l for l in _load().layers}["domain"]
    assert layer.modules == ["CastDomain"]
    assert layer.packages == ["dev.tvcast.domain"]
    assert layer.allow_layers == []
    assert "Foundation" in layer.allow
    assert "kotlin.*" in layer.allow


def test_app_layer_allows_everything():
    layer = {l.name: l for l in _load().layers}["app"]
    assert layer.allow == ["*"]
    for other in ["domain", "protocol", "transport", "infrastructure", "presentation"]:
        assert other in layer.allow_layers


def test_infrastructure_allow_layers_excludes_presentation_and_app():
    layer = {l.name: l for l in _load().layers}["infrastructure"]
    assert set(layer.allow_layers) == {"domain", "protocol", "transport"}


def test_cli_against_real_repo_root_exits_zero_when_unscaffolded():
    code = main(["--config", CONFIG_PATH, "--root", REPO_ROOT])
    assert code == 0
