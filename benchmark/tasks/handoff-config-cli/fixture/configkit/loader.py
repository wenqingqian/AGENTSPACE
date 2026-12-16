"""Loading and merging the configuration layers."""

import copy
import json
import os

from . import env, paths
from .merge import apply_override, deep_merge

__all__ = ["ConfigError", "load_config"]


class ConfigError(Exception):
    """Raised when configuration cannot be loaded or applied."""


class _Unset(object):
    def __repr__(self):
        return "UNSET"


UNSET = _Unset()


def _user_config_path(environ):
    explicit = environ.get("CONFIGKIT_USER_CONFIG")
    if explicit:
        return explicit
    xdg = environ.get("XDG_CONFIG_HOME")
    if xdg:
        return os.path.join(xdg, "configkit", "config.json")
    return os.path.join(os.path.expanduser("~"), ".config", "configkit", "config.json")


def _read_file(path):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except OSError as exc:
        raise ConfigError("cannot read %s: %s" % (path, exc))
    except ValueError as exc:
        raise ConfigError("invalid JSON in %s: %s" % (path, exc))
    if not isinstance(data, dict):
        raise ConfigError("configuration root in %s must be an object" % (path,))
    return data


def _merge_file(config, path, environ):
    if not os.path.exists(path):
        raise ConfigError("configuration file not found: %s" % (path,))
    data = _read_file(path)
    try:
        data = env.expand_tree(data, environ)
    except ValueError as exc:
        raise ConfigError("%s: %s" % (path, exc))
    base_dir = os.path.dirname(os.path.abspath(path))
    data = paths.resolve_tree(data, base_dir)
    return deep_merge(config, data)


def load_config(
    defaults=None,
    *,
    config_files=(),
    user_path=UNSET,
    project_path=UNSET,
    environ=None,
    overrides=(),
    cwd=None,
):
    """Build a configuration mapping from all documented layers."""
    if defaults is None:
        defaults = {}
    if not isinstance(defaults, dict):
        raise ConfigError("defaults must be a mapping")
    if environ is None:
        environ = os.environ
    base_dir = os.getcwd() if cwd is None else cwd

    config = copy.deepcopy(defaults)

    if user_path is UNSET:
        user_path = _user_config_path(environ)
    if user_path is not None:
        config = _merge_file(config, user_path, environ)

    try:
        config = deep_merge(config, env.environment_layer(environ))
    except ValueError as exc:
        raise ConfigError("environment layer: %s" % (exc,))

    if project_path is UNSET:
        project_path = os.path.join(base_dir, "configkit.json")
    if project_path is not None:
        config = _merge_file(config, project_path, environ)

    for path in reversed(list(config_files)):
        config = _merge_file(config, path, environ)

    for expression in overrides:
        try:
            apply_override(config, expression)
        except ValueError as exc:
            raise ConfigError(str(exc))
    return config
