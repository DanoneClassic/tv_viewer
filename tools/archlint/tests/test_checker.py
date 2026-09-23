"""Behaviour tests for archlint's import classification and allow rules."""

from tools.archlint.checker import is_import_allowed, matches
from tools.archlint.config import Layer

domain = Layer(
    name="domain",
    paths=["mac/Sources/CastDomain", "tv/domain/src/main"],
    modules=["CastDomain"],
    packages=["dev.tvcast.domain"],
    allow=["Foundation", "kotlin.*", "kotlinx.coroutines.*", "java.util.*"],
    allow_layers=[],
)
infrastructure = Layer(
    name="infrastructure",
    paths=["mac/Sources/CastInfrastructure"],
    modules=["CastInfrastructure"],
    packages=["dev.tvcast.platform"],
    allow=["Foundation", "Network"],
    allow_layers=["domain", "protocol"],
)
app = Layer(
    name="app",
    paths=["mac/Sources/TVCastApp"],
    modules=["TVCastApp"],
    packages=["dev.tvcast.app"],
    allow=["*"],
    allow_layers=["domain", "infrastructure", "protocol", "presentation"],
)

all_layers = [domain, infrastructure, app]


# -- matches() boundary rules --------------------------------------------


def test_wildcard_pattern_matches_exact_and_sub_packages():
    assert matches("kotlin.*", "kotlin") is True
    assert matches("kotlin.*", "kotlin.collections.List") is True


def test_wildcard_pattern_does_not_match_similar_prefixed_package():
    assert matches("kotlin.*", "kotlinx.coroutines.Foo") is False


def test_java_wildcard_does_not_match_javax():
    assert matches("java.*", "javax.crypto.Cipher") is False
    assert matches("java.*", "java.util.UUID") is True


def test_star_pattern_matches_anything():
    assert matches("*", "anything.at.all") is True


def test_exact_pattern_matches_only_exact_or_dotted_child():
    assert matches("Foundation", "Foundation") is True
    assert matches("Foundation", "FoundationExtras") is False


# -- is_import_allowed(): own layer --------------------------------------


def test_own_swift_module_is_always_allowed():
    assert is_import_allowed(domain, all_layers, "CastDomain") is True


def test_own_kotlin_package_is_always_allowed():
    assert is_import_allowed(domain, all_layers, "dev.tvcast.domain.TVDevice") is True


# -- is_import_allowed(): other layers ------------------------------------


def test_layer_import_allowed_when_in_allow_layers():
    assert is_import_allowed(infrastructure, all_layers, "CastDomain") is True


def test_layer_import_forbidden_when_not_in_allow_layers():
    assert is_import_allowed(domain, all_layers, "CastInfrastructure") is False


def test_kotlin_layer_import_forbidden_when_not_in_allow_layers():
    assert is_import_allowed(domain, all_layers, "dev.tvcast.platform.Sink") is False


# -- is_import_allowed(): external imports --------------------------------


def test_external_import_allowed_by_pattern():
    assert is_import_allowed(domain, all_layers, "Foundation") is True


def test_external_import_forbidden_when_not_in_allow():
    assert is_import_allowed(domain, all_layers, "Network") is False


def test_external_wildcard_boundary_is_enforced_for_layers_too():
    assert is_import_allowed(domain, all_layers, "kotlinx.foo.Bar") is False
    assert is_import_allowed(domain, all_layers, "kotlinx.coroutines.flow.Flow") is True


def test_app_layer_star_allow_permits_any_external_import():
    assert is_import_allowed(app, all_layers, "AnythingAtAll") is True
