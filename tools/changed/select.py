"""Pure mapping from changed repo paths to the SwiftPM targets / Gradle modules to check.

Tests run for the changed unit *and everything that depends on it* (a lower
layer can break its dependents); mutation runs only for the changed unit,
because surviving mutants are a property of that unit's own tests.
"""

import re
from dataclasses import dataclass, field
from typing import Dict, Iterable, List, Set, Tuple

# A change to any of these can alter what every unit builds or how it is judged.
EVERYTHING_NAMES = {
    "Package.swift", "build.gradle.kts", "settings.gradle.kts", "libs.versions.toml",
    "gradle.properties", "Makefile", "muter.conf.yml",
}
EVERYTHING_PREFIXES = ("tools/", "specs/")  # specs are shared by both platforms
SHARED_SWIFT_TARGETS = {"TestSupport"}      # imported by every test target

_SWIFT_SOURCE = re.compile(r"^mac/Sources/([^/]+)/.+\.swift$")
_SWIFT_TEST = re.compile(r"^mac/Tests/([^/]+)/")
_KOTLIN = re.compile(r"^tv/([^/]+)/src/(main|test)/(?:kotlin|java)/(.+)\.kt$")
_KOTLIN_ANY = re.compile(r"^tv/([^/]+)/src/(main|test)/")
_KOTLIN_LAYER_PATH = re.compile(r"^tv/([^/]+)/src/main")


@dataclass
class Selection:
    everything: bool = False
    swift_tests: List[str] = field(default_factory=list)
    swift_mutation: List[str] = field(default_factory=list)
    swift_files: List[str] = field(default_factory=list)
    gradle_tests: List[str] = field(default_factory=list)
    gradle_mutation: List[str] = field(default_factory=list)
    kotlin_classes: List[str] = field(default_factory=list)


def select(paths: Iterable[str], layers) -> Selection:
    paths = list(paths)
    layer_by_name = {layer.name: layer for layer in layers}
    swift = _Platform({m: layer.name for layer in layers for m in layer.modules}, layer_by_name)
    gradle = _Platform(_gradle_unit_layers(layers), layer_by_name)
    swift_changed, swift_sources, swift_files = _swift_changes(paths)
    gradle_changed, gradle_sources, classes = _kotlin_changes(paths)
    return Selection(
        everything=any(_selects_everything(path) for path in paths),
        swift_tests=sorted(unit + "Tests" for unit in swift.impacted(swift_changed)),
        swift_mutation=sorted(swift_sources),
        swift_files=sorted(swift_files),
        gradle_tests=sorted(gradle.impacted(gradle_changed)),
        gradle_mutation=sorted(gradle_sources),
        kotlin_classes=sorted(classes),
    )


def _selects_everything(path: str) -> bool:
    return path.split("/")[-1] in EVERYTHING_NAMES or path.startswith(EVERYTHING_PREFIXES)


def _swift_changes(paths) -> Tuple[Set[str], Set[str], Set[str]]:
    changed: Set[str] = set()
    sources: Set[str] = set()
    files: Set[str] = set()
    for path in paths:
        source = _SWIFT_SOURCE.match(path)
        test = _SWIFT_TEST.match(path)
        if source:
            changed.add(source.group(1))
            sources.add(source.group(1))
            files.add(path)
        elif test:
            changed.add(_strip_tests(test.group(1)))
    return changed, sources, files


def _strip_tests(name: str) -> str:
    return name[: -len("Tests")] if name.endswith("Tests") and name != "Tests" else name


def _kotlin_changes(paths) -> Tuple[Set[str], Set[str], Set[str]]:
    changed: Set[str] = set()
    sources: Set[str] = set()
    classes: Set[str] = set()
    for path in paths:
        any_kotlin = _KOTLIN_ANY.match(path)
        if any_kotlin:
            changed.add(any_kotlin.group(1))
        kotlin = _KOTLIN.match(path)
        if kotlin and kotlin.group(2) == "main":
            sources.add(kotlin.group(1))
            # Trailing * also covers nested, companion and FooKt file classes.
            classes.add(kotlin.group(3).replace("/", ".") + "*")
    return changed, sources, classes


def _gradle_unit_layers(layers) -> Dict[str, str]:
    result: Dict[str, str] = {}
    for layer in layers:
        for path in layer.paths:
            match = _KOTLIN_LAYER_PATH.match(path)
            if match:
                result[match.group(1)] = layer.name
    return result


class _Platform:
    """The units (targets or modules) of one platform and their layer dependencies."""

    def __init__(self, unit_layer: Dict[str, str], layers) -> None:
        self._unit_layer = unit_layer
        self._layers = layers

    def impacted(self, changed: Set[str]) -> Set[str]:
        result = set(changed)
        for unit in changed:
            result |= self._dependents(unit)
        if changed & SHARED_SWIFT_TARGETS:
            result |= set(self._unit_layer)
        return result

    def _dependents(self, unit: str) -> Set[str]:
        layer = self._unit_layer.get(unit)
        if layer is None:
            return set()
        names = self._dependent_layers(layer)
        return {u for u, owner in self._unit_layer.items() if owner in names}

    def _dependent_layers(self, layer: str) -> Set[str]:
        found: Set[str] = set()
        pending = [layer]
        while pending:
            current = pending.pop()
            for name, candidate in self._layers.items():
                if current in candidate.allow_layers and name not in found:
                    found.add(name)
                    pending.append(name)
        return found
