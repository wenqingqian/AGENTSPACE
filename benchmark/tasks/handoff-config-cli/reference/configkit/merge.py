"""Merging configuration layers and applying dotted-path overrides."""

import copy
import re

from .coerce import coerce_scalar

__all__ = ["deep_merge", "apply_override", "parse_key"]

_SEGMENT = re.compile(r"^([A-Za-z_][A-Za-z0-9_-]*)(?:\[([0-9]*)\])?$")


def deep_merge(base, overlay):
    """Return a new mapping with ``overlay`` merged on top of ``base``."""
    result = copy.deepcopy(base)
    for key, value in overlay.items():
        existing = result.get(key)
        if isinstance(existing, dict) and isinstance(value, dict):
            result[key] = deep_merge(existing, value)
        else:
            result[key] = copy.deepcopy(value)
    return result


def parse_key(key):
    """Split a dotted override key into ``(name, index)`` components.

    ``index`` is ``None`` for a plain key, ``""`` for the append marker, and an
    integer string for a numerical index.
    """
    if not key:
        raise ValueError("empty key")
    components = []
    for raw in key.split("."):
        if not raw:
            raise ValueError("empty key component in %r" % (key,))
        match = _SEGMENT.match(raw)
        if match is None:
            raise ValueError("invalid key component %r in %r" % (raw, key))
        name, index = match.group(1), match.group(2)
        if index is not None and index != "":
            if len(index) > 1 and index.startswith("0"):
                raise ValueError("invalid list index in %r" % (key,))
            index = int(index)
        components.append((name, index))
    return components


def apply_override(config, expression):
    """Apply one ``KEY=VALUE`` override to ``config`` in place."""
    key, separator, raw_value = expression.partition("=")
    if not separator:
        raise ValueError("override must be KEY=VALUE: %r" % (expression,))
    if not key:
        raise ValueError("override has an empty key: %r" % (expression,))
    value = coerce_scalar(raw_value)
    components = parse_key(key)
    _assign(config, components, value)


def _assign(config, components, value):
    current = config
    for position, (name, index) in enumerate(components):
        last = position == len(components) - 1
        if index is None:
            if last:
                current[name] = value
                continue
            child = current.get(name)
            if name not in current:
                child = {}
                current[name] = child
            elif not isinstance(child, dict):
                raise ValueError("cannot descend into non-mapping key %r" % (name,))
            current = child
            continue

        if name not in current:
            container = []
            current[name] = container
        else:
            container = current[name]
        if not isinstance(container, list):
            raise ValueError("key %r is not a list" % (name,))

        if index == "":
            if not last:
                raise ValueError("append marker must be the last component")
            container.append(value)
            continue

        if index > len(container):
            raise ValueError("list index out of range for key %r" % (name,))
        if last:
            if index == len(container):
                container.append(value)
            else:
                container[index] = value
            continue
        if index == len(container):
            container.append({})
        elif not isinstance(container[index], dict):
            raise ValueError("cannot descend into non-mapping list element")
        current = container[index]


def get_value(config, key):
    """Read a dotted key (without append markers) from ``config``."""
    current = config
    for name, index in parse_key(key):
        if index == "":
            raise ValueError("append marker is not valid for --get")
        if index is None:
            if not isinstance(current, dict) or name not in current:
                raise KeyError(key)
            current = current[name]
            continue
        if not isinstance(current, dict) or name not in current:
            raise KeyError(key)
        container = current[name]
        if not isinstance(container, list) or index >= len(container):
            raise KeyError(key)
        current = container[index]
    return current
