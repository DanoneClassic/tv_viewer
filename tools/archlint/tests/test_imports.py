"""Behaviour tests for extracting import identities from source lines.

Swift import identity is the module name (the first path component).
Kotlin import identity is the full dotted path (minus any `as alias`),
which the checker later matches by dot-boundary prefix.
"""

from tools.archlint.imports import extract_kotlin_import, extract_swift_import


def test_swift_plain_import_yields_module_name():
    assert extract_swift_import("import Foundation") == "Foundation"


def test_swift_testable_import_yields_module_name():
    assert extract_swift_import("@testable import CastDomain") == "CastDomain"


def test_swift_preconcurrency_import_yields_module_name():
    assert extract_swift_import("@preconcurrency import Network") == "Network"


def test_swift_import_struct_yields_owning_module_name():
    assert extract_swift_import("import struct Foundation.Date") == "Foundation"


def test_swift_import_class_yields_owning_module_name():
    assert extract_swift_import("import class UIKit.UIView") == "UIKit"


def test_swift_non_import_line_yields_none():
    assert extract_swift_import("let x = Network()") is None
    assert extract_swift_import("// import Network") is None


def test_swift_indented_import_is_recognized():
    assert extract_swift_import("    import Foundation") == "Foundation"


def test_kotlin_plain_import_yields_dotted_path():
    assert extract_kotlin_import("import dev.tvcast.domain.TVDevice") == "dev.tvcast.domain.TVDevice"


def test_kotlin_wildcard_import_yields_dotted_path_with_star():
    assert extract_kotlin_import("import kotlin.collections.*") == "kotlin.collections.*"


def test_kotlin_aliased_import_drops_alias():
    assert extract_kotlin_import("import dev.tvcast.domain.TVDevice as Device") == "dev.tvcast.domain.TVDevice"


def test_kotlin_non_import_line_yields_none():
    assert extract_kotlin_import("val x = Foo()") is None
    assert extract_kotlin_import("// import kotlin.Foo") is None


def test_kotlin_indented_import_is_recognized():
    assert extract_kotlin_import("  import java.util.UUID") == "java.util.UUID"
