"""Layered configuration for Python tools."""

from .loader import ConfigError, load_config

__version__ = "0.4.2"

__all__ = ["ConfigError", "load_config", "__version__"]
