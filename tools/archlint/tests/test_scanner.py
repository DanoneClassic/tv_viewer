"""Behaviour tests for locating source files and their import lines."""

from tools.archlint.config import DEFAULT_EXCLUDE, Layer
from tools.archlint.scanner import iter_import_lines, iter_source_files


def _write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def test_finds_swift_and_kotlin_files_under_layer_paths(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Foundation\n")
    _write(tmp_path / "tv/domain/src/main/Bar.kt", "import kotlin.Unit\n")
    _write(tmp_path / "mac/Sources/CastDomain/Notes.txt", "not source\n")
    layer = Layer(
        name="domain",
        paths=["mac/Sources/CastDomain", "tv/domain/src/main"],
        modules=[],
        packages=[],
        allow=[],
        allow_layers=[],
    )
    files = sorted(iter_source_files(str(tmp_path), layer, DEFAULT_EXCLUDE))
    assert files == ["mac/Sources/CastDomain/Foo.swift", "tv/domain/src/main/Bar.kt"]


def test_missing_layer_path_yields_no_files_and_no_error(tmp_path):
    layer = Layer(
        name="domain",
        paths=["mac/Sources/CastDomain"],
        modules=[],
        packages=[],
        allow=[],
        allow_layers=[],
    )
    assert list(iter_source_files(str(tmp_path), layer, DEFAULT_EXCLUDE)) == []


def test_excludes_default_test_directories(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Foo.swift", "import Foundation\n")
    _write(tmp_path / "mac/Tests/CastDomainTests/FooTests.swift", "import Foundation\n")
    _write(tmp_path / "tv/domain/src/test/BarTest.kt", "import kotlin.Unit\n")
    layer = Layer(
        name="domain",
        paths=["mac/Sources", "mac/Tests", "tv/domain/src"],
        modules=[],
        packages=[],
        allow=[],
        allow_layers=[],
    )
    files = list(iter_source_files(str(tmp_path), layer, DEFAULT_EXCLUDE))
    assert "mac/Sources/CastDomain/Foo.swift" in files
    assert not any("Tests" in f for f in files)
    assert not any("src/test" in f for f in files)


def test_custom_exclude_globs_override_scanning(tmp_path):
    _write(tmp_path / "mac/Sources/CastDomain/Generated/Foo.swift", "import Foundation\n")
    layer = Layer(
        name="domain",
        paths=["mac/Sources/CastDomain"],
        modules=[],
        packages=[],
        allow=[],
        allow_layers=[],
    )
    files = list(iter_source_files(str(tmp_path), layer, ["**/Generated/**"]))
    assert files == []


def test_iter_import_lines_yields_line_number_and_import_text(tmp_path):
    _write(
        tmp_path / "Foo.swift",
        "// header\nimport Foundation\nimport Network\n",
    )
    lines = list(iter_import_lines(str(tmp_path / "Foo.swift")))
    assert lines == [(2, "Foundation"), (3, "Network")]


def test_iter_import_lines_handles_kotlin_extension(tmp_path):
    _write(tmp_path / "Bar.kt", "import kotlin.Unit\nval x = 1\n")
    lines = list(iter_import_lines(str(tmp_path / "Bar.kt")))
    assert lines == [(1, "kotlin.Unit")]
