"""Scalar coercion for environment values and command-line overrides."""

import re

__all__ = ["coerce_scalar"]

_INTEGER = re.compile(r"-?(?:0|[1-9][0-9]*)\Z")
_FLOAT = re.compile(r"-?(?:0|[1-9][0-9]*)\.[0-9]+\Z")

_TRUE_WORDS = ("true", "yes", "on")
_FALSE_WORDS = ("false", "no", "off")


def coerce_scalar(value):
    """Convert a configuration string to bool, int, float, None, or str."""
    if not isinstance(value, str):
        return value

    lowered = value.lower()
    if lowered in _TRUE_WORDS:
        return True
    if lowered in _FALSE_WORDS:
        return False
    if value == "null":
        return None
    if _INTEGER.match(value):
        return int(value)
    if _FLOAT.match(value):
        return float(value)
    return value
