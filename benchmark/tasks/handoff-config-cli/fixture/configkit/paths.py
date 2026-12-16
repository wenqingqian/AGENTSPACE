"""Resolution of path-valued configuration keys."""

import os

__all__ = ["is_path_key", "resolve_tree"]

_EXACT_NAMES = ("path", "file", "dir")
_SUFFIXES = ("_path", "_file", "_dir")


def is_path_key(name):
    if name in _EXACT_NAMES:
        return True
    return any(name.endswith(suffix) for suffix in _SUFFIXES)


def resolve_tree(value, base_dir):
    """Resolve relative path values in place and return the value."""
    if isinstance(value, dict):
        for key, item in value.items():
            if is_path_key(key) and isinstance(item, str):
                if not item or os.path.isabs(item) or item.startswith("~"):
                    continue
                value[key] = os.path.normpath(os.path.join(os.getcwd(), item))
            else:
                resolve_tree(item, base_dir)
    elif isinstance(value, list):
        for item in value:
            resolve_tree(item, base_dir)
    return value
