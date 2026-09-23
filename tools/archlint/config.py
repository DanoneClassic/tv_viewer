"""Load and validate archlint's `layers.toml` and `exceptions.toml`."""

from collections import namedtuple

from tools.archlint.toml_lite import TomlError, loads

DEFAULT_EXCLUDE = ["**/Tests/**", "**/src/test/**", "**/src/androidTest/**"]

Layer = namedtuple(
    "Layer",
    ["name", "paths", "modules", "packages", "allow", "allow_layers"],
)
LayersConfig = namedtuple("LayersConfig", ["layers", "exclude"])
Exception_ = namedtuple("Exception_", ["file", "import_pattern", "adr"])


class ConfigError(ValueError):
    """Raised when a config file is malformed or fails validation."""


def parse_layers_config(text):
    """Parse `layers.toml` text into a `LayersConfig`."""
    try:
        doc = loads(text)
    except TomlError as error:
        raise ConfigError(str(error)) from error

    layer_entries = doc.get("layer", [])
    if not layer_entries:
        raise ConfigError("layers.toml must declare at least one [[layer]]")

    layers = [_build_layer(entry) for entry in layer_entries]
    exclude = doc.get("exclude", list(DEFAULT_EXCLUDE))
    return LayersConfig(layers=layers, exclude=exclude)


def _build_layer(entry):
    name = entry.get("name")
    if not name:
        raise ConfigError(f"[[layer]] entry missing required 'name': {entry!r}")
    return Layer(
        name=name,
        paths=entry.get("paths", []),
        modules=entry.get("modules", []),
        packages=entry.get("packages", []),
        allow=entry.get("allow", []),
        allow_layers=entry.get("allow_layers", []),
    )


def parse_exceptions(text):
    """Parse `exceptions.toml` text into a list of `Exception_` entries."""
    try:
        doc = loads(text)
    except TomlError as error:
        raise ConfigError(str(error)) from error

    return [_build_exception(entry) for entry in doc.get("exception", [])]


def _build_exception(entry):
    adr = entry.get("adr")
    if not adr:
        raise ConfigError(
            f"exceptions.toml entry without 'adr' is not allowed: {entry!r}"
        )
    return Exception_(
        file=entry.get("file", ""),
        import_pattern=entry.get("import", ""),
        adr=adr,
    )
