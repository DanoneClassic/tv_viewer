"""Classify an import against a layer's rules.

An import is one of three kinds, decided by which layer's own modules
or packages it matches:
  - own layer   -> always allowed
  - other layer -> allowed only if that layer is in `allow_layers`
  - external    -> allowed only if it matches an `allow` pattern

Both layer identity (`modules` / `packages`) and `allow` patterns use
the same dot-boundary matching: a pattern `X` or `X.*` matches `X`
itself or anything starting with `X.`, so `kotlin.*` does not match
`kotlinx.coroutines` and `java.*` does not match `javax.crypto`.
"""


def matches(pattern, path):
    """True if `path` is `pattern` itself, or a dotted child of it."""
    if pattern == "*":
        return True
    prefix = pattern[:-2] if pattern.endswith(".*") else pattern
    return path == prefix or path.startswith(prefix + ".")


def is_import_allowed(layer, all_layers, import_path):
    """True if `layer` may import `import_path`."""
    owner = _owning_layer(all_layers, import_path)
    if owner is None:
        return _matches_any(layer.allow, import_path)
    if owner.name == layer.name:
        return True
    return owner.name in layer.allow_layers


def _owning_layer(all_layers, import_path):
    for layer in all_layers:
        identities = layer.modules + layer.packages
        if _matches_any(identities, import_path):
            return layer
    return None


def _matches_any(patterns, path):
    return any(matches(pattern, path) for pattern in patterns)
