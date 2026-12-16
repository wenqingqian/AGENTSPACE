"""Ordered storage for cache entries.

Keys are held from least recently used (first) to most recently used
(last). That order is also the order exposed by ``Cache.keys`` and
``Cache.items``.
"""

from collections import OrderedDict

__all__ = ["LRUStore"]


class LRUStore:
    """An insertion-ordered mapping whose order doubles as recency order."""

    def __init__(self):
        self._entries = OrderedDict()

    def __len__(self):
        return len(self._entries)

    def __contains__(self, key):
        return key in self._entries

    def __iter__(self):
        return iter(self._entries)

    def get(self, key):
        return self._entries.get(key)

    def put(self, entry):
        """Insert or replace ``entry`` and mark its key most recently used."""
        self._entries[entry.key] = entry
        self._entries.move_to_end(entry.key)

    def touch(self, key):
        """Mark ``key`` as most recently used."""
        self._entries.move_to_end(key)

    def discard(self, key):
        self._entries.pop(key, None)

    def clear(self):
        self._entries.clear()

    def eviction_key(self):
        """Return the least recently used key, or None when empty."""
        if not self._entries:
            return None
        return next(iter(self._entries))

    def keys(self):
        return list(self._entries)

    def entries(self):
        return list(self._entries.values())
