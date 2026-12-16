"""Environment-variable layer and ``${VAR}`` expansion."""

import re

from .coerce import coerce_scalar

__all__ = ["expand_tree", "environment_layer", "RESERVED"]

PREFIX = "CONFIGKIT_"
RESERVED = ("CONFIGKIT_USER_CONFIG",)

_NAME = re.compile(r"^[A-Za-z0-9_]+$")
_VARIABLE = re.compile(r"\$\$|\$\{([A-Za-z_][A-Za-z0-9_]*)\}")


def expand_string(text, environ):
    """Expand ``${NAME}`` references in one string."""

    def replace(match):
        if match.group(0) == "$$":
            return "$"
        name = match.group(1)
        if name not in environ:
            raise ValueError("undefined environment variable: %s" % (name,))
        return environ[name]

    return _VARIABLE.sub(replace, text)


def expand_tree(value, environ):
    """Recursively expand environment references in a JSON-like value."""
    if isinstance(value, str):
        return expand_string(value, environ)
    if isinstance(value, dict):
        return {key: expand_tree(item, environ) for key, item in value.items()}
    if isinstance(value, list):
        return [expand_tree(item, environ) for item in value]
    return value


def _insert(target, parts, value):
    current = target
    for part in parts[:-1]:
        child = current.get(part)
        if child is None:
            child = {}
            current[part] = child
        elif not isinstance(child, dict):
            raise ValueError("environment key %r conflicts with a scalar" % (part,))
        current = child
    current[parts[-1]] = value


def environment_layer(environ):
    """Build the nested mapping contributed by ``CONFIGKIT_*`` variables."""
    layer = {}
    for variable, raw_value in environ.items():
        if not variable.startswith(PREFIX) or variable in RESERVED:
            continue
        remainder = variable[len(PREFIX):]
        if not remainder or _NAME.match(remainder) is None:
            continue
        parts = remainder.lower().split("__")
        if any(not part for part in parts):
            continue
        _insert(layer, parts, coerce_scalar(raw_value))
    return layer
