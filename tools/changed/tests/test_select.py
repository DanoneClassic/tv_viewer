import pytest

from tools.archlint.config import parse_layers_config
from tools.changed.select import select

LAYERS = parse_layers_config(
    """
[[layer]]
name = "domain"
paths = ["mac/Sources/CastDomain", "tv/domain/src/main"]
modules = ["CastDomain"]
allow_layers = []

[[layer]]
name = "protocol"
paths = ["mac/Sources/CastProtocol", "tv/protocol/src/main"]
modules = ["CastProtocol"]
allow_layers = []

[[layer]]
name = "transport"
paths = ["tv/transport/src/main"]
modules = []
allow_layers = ["domain", "protocol"]

[[layer]]
name = "infrastructure"
paths = ["mac/Sources/CastInfrastructure", "tv/platform/src/main"]
modules = ["CastInfrastructure"]
allow_layers = ["domain", "protocol", "transport"]

[[layer]]
name = "presentation"
paths = ["mac/Sources/CastPresentation", "tv/presentation/src/main"]
modules = ["CastPresentation"]
allow_layers = ["domain"]

[[layer]]
name = "app"
paths = ["mac/Sources/TVCastApp", "tv/app/src/main"]
modules = ["TVCastApp"]
allow_layers = ["domain", "protocol", "transport", "infrastructure", "presentation"]
"""
).layers

ALL_SWIFT_TESTS = [
    "CastDomainTests", "CastInfrastructureTests", "CastPresentationTests",
    "CastProtocolTests", "TVCastAppTests",
]


def test_no_paths_select_nothing():
    selection = select([], LAYERS)
    assert not selection.everything
    assert selection.swift_tests == []
    assert selection.gradle_tests == []


def test_docs_only_change_selects_nothing():
    selection = select(["docs/plan.md", "README.md"], LAYERS)
    assert not selection.everything
    assert selection.swift_tests == [] and selection.gradle_tests == []


def test_swift_leaf_source_selects_itself_and_its_own_mutation_and_file():
    selection = select(["mac/Sources/CastPresentation/Vm.swift"], LAYERS)
    assert selection.swift_tests == ["CastPresentationTests", "TVCastAppTests"]
    assert selection.swift_mutation == ["CastPresentation"]
    assert selection.swift_files == ["mac/Sources/CastPresentation/Vm.swift"]
    assert selection.gradle_tests == []


def test_swift_test_file_selects_target_tests_but_no_mutation():
    selection = select(["mac/Tests/CastProtocolTests/FooTests.swift"], LAYERS)
    assert selection.swift_tests == ["CastInfrastructureTests", "CastProtocolTests", "TVCastAppTests"]
    assert selection.swift_mutation == []
    assert selection.swift_files == []


def test_lower_layer_change_selects_dependents_tests_but_mutation_only_for_itself():
    selection = select(["mac/Sources/CastDomain/State.swift"], LAYERS)
    assert selection.swift_tests == [
        "CastDomainTests", "CastInfrastructureTests", "CastPresentationTests", "TVCastAppTests"]
    assert selection.swift_mutation == ["CastDomain"]


def test_dependents_are_transitive():
    selection = select(["mac/Sources/CastProtocol/Codec.swift"], LAYERS)
    assert selection.swift_tests == ["CastInfrastructureTests", "CastProtocolTests", "TVCastAppTests"]


def test_gradle_module_change_selects_module_and_dependent_modules():
    selection = select(["tv/transport/src/main/kotlin/dev/tvcast/transport/Conn.kt"], LAYERS)
    assert selection.gradle_tests == ["app", "platform", "transport"]
    assert selection.gradle_mutation == ["transport"]
    assert selection.swift_tests == []


def test_kotlin_source_maps_to_class_pattern_including_nested_and_file_classes():
    selection = select(["tv/protocol/src/main/kotlin/dev/tvcast/protocol/FrameReassembler.kt"], LAYERS)
    assert selection.kotlin_classes == ["dev.tvcast.protocol.FrameReassembler*"]


def test_kotlin_test_change_has_no_classes_or_mutation():
    selection = select(["tv/domain/src/test/kotlin/dev/tvcast/domain/XTest.kt"], LAYERS)
    assert selection.kotlin_classes == []
    assert selection.gradle_mutation == []
    assert "domain" in selection.gradle_tests


def test_module_outside_layers_selects_only_itself():
    selection = select(["tv/receiver-cli/src/main/kotlin/dev/tvcast/cli/Main.kt"], LAYERS)
    assert selection.gradle_tests == ["receiver-cli"]


def test_shared_test_support_selects_all_swift_targets():
    selection = select(["mac/Tests/TestSupport/Fake.swift"], LAYERS)
    assert set(ALL_SWIFT_TESTS) <= set(selection.swift_tests)
    assert selection.swift_mutation == []


@pytest.mark.parametrize("path", [
    "mac/Package.swift",
    "tv/build.gradle.kts",
    "tv/domain/build.gradle.kts",
    "tv/settings.gradle.kts",
    "tv/gradle/libs.versions.toml",
    "Makefile",
    "tools/crap/cli.py",
    "specs/vectors/media_header.json",
])
def test_build_definition_tooling_or_spec_changes_select_everything(path):
    selection = select([path, "docs/x.md"], LAYERS)
    assert selection.everything


def test_selection_lists_are_deduplicated_and_sorted():
    selection = select([
        "mac/Sources/CastPresentation/B.swift",
        "mac/Sources/CastPresentation/A.swift",
        "mac/Sources/CastPresentation/A.swift",
    ], LAYERS)
    assert selection.swift_files == [
        "mac/Sources/CastPresentation/A.swift", "mac/Sources/CastPresentation/B.swift"]
    assert selection.swift_tests == ["CastPresentationTests", "TVCastAppTests"]


def test_unknown_swift_target_selects_itself_and_its_tests():
    selection = select(["mac/Sources/NewThing/X.swift"], LAYERS)
    assert selection.swift_tests == ["NewThingTests"]
    assert selection.swift_mutation == ["NewThing"]
