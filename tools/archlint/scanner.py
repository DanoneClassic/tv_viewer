"""Walk a layer's declared paths for Swift/Kotlin sources and their imports."""

import fnmatch
import os

from tools.archlint.imports import extract_kotlin_import, extract_swift_import

_EXTRACTORS = {
    ".swift": extract_swift_import,
    ".kt": extract_kotlin_import,
}


def iter_source_files(root, layer, exclude_globs):
    """Yield root-relative posix paths of sources belonging to `layer`."""
    for layer_path in layer.paths:
        abs_layer_path = os.path.join(root, layer_path)
        if os.path.isdir(abs_layer_path):
            yield from _iter_layer_dir(root, abs_layer_path, exclude_globs)


def _iter_layer_dir(root, abs_layer_path, exclude_globs):
    for abs_file in _walk_files(abs_layer_path):
        rel_path = _accepted_rel_path(root, abs_file, exclude_globs)
        if rel_path is not None:
            yield rel_path


def _accepted_rel_path(root, abs_file, exclude_globs):
    rel_path = os.path.relpath(abs_file, root).replace(os.sep, "/")
    if os.path.splitext(rel_path)[1] not in _EXTRACTORS:
        return None
    if _is_excluded(rel_path, exclude_globs):
        return None
    return rel_path


def iter_import_lines(abs_file_path):
    """Yield (1-based line number, import text) for each import in the file."""
    extractor = _EXTRACTORS[os.path.splitext(abs_file_path)[1]]
    with open(abs_file_path, "r", encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, start=1):
            import_text = extractor(line)
            if import_text is not None:
                yield line_number, import_text


def _walk_files(abs_dir):
    for dirpath, _dirnames, filenames in os.walk(abs_dir):
        for filename in filenames:
            yield os.path.join(dirpath, filename)


def _is_excluded(rel_path, exclude_globs):
    return any(fnmatch.fnmatch(rel_path, pattern) for pattern in exclude_globs)
