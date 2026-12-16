"""cachekit: a small TTL + LRU cache with size accounting.

The public surface is ``Cache`` and ``CacheStats``; ``DEFAULT_TTL`` is the
sentinel accepted by ``Cache.set`` and ``Cache.get_or_load``.
"""

from .backend import Cache
from .stats import CacheStats
from .ttl import DEFAULT_TTL, system_clock

__all__ = ["Cache", "CacheStats", "DEFAULT_TTL", "system_clock"]

__version__ = "1.0.0"
