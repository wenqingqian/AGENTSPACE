"""Cache entries and the public ``Cache`` class."""

from .loader import SingleFlight
from .lru import LRUStore
from .stats import CacheStats
from .ttl import DEFAULT_TTL, deadline_for, is_expired, system_clock

__all__ = ["Cache", "Entry"]


class Entry:
    """One stored value together with its size and expiry metadata."""

    __slots__ = ("key", "value", "size", "stored_at", "deadline")

    def __init__(self, key, value, size, stored_at, deadline):
        self.key = key
        self.value = value
        self.size = size
        self.stored_at = stored_at
        self.deadline = deadline


class Cache:
    """A size-bounded cache with TTL expiry and LRU reclamation."""

    def __init__(self, capacity, ttl=None, sizefn=None, clock=None):
        if capacity <= 0:
            raise ValueError("capacity must be positive")
        if ttl is not None and ttl < 0:
            raise ValueError("ttl must be non-negative or None")
        self._capacity = capacity
        self._default_ttl = ttl
        self._sizefn = sizefn
        self._clock = clock if clock is not None else system_clock
        self._store = LRUStore()
        self._stats = CacheStats()
        self._flight = SingleFlight(self)

    # -- configuration ---------------------------------------------------

    @property
    def capacity(self):
        return self._capacity

    @property
    def ttl(self):
        return self._default_ttl

    @property
    def stats(self):
        return self._stats.copy()

    def reset_stats(self):
        """Reset every counter to zero."""
        self._stats.reset()

    # -- reads -----------------------------------------------------------

    def _lookup(self, key):
        """Look ``key`` up and update recency and counters.

        Returns ``(found, value)`` where ``found`` is true only for a live
        entry. Missing and expired entries record a miss; expired entries
        also record an expiration and are removed.
        """
        now = self._clock()
        entry = self._store.get(key)
        if entry is None:
            self._stats.record_miss()
            return False, None
        if is_expired(now, entry.deadline):
            self._store.discard(key)
            self._stats.record_expired_lookup()
            return False, None
        self._store.touch(key)
        self._stats.record_hit()
        return True, entry.value

    def get(self, key, default=None):
        """Return the live value for ``key`` or ``default``."""
        found, value = self._lookup(key)
        return value if found else default

    def get_or_load(self, key, loader, ttl=DEFAULT_TTL):
        """Return the cached value or load it through ``loader``.

        Concurrent callers that miss on the same key share one loader
        invocation; see ``SingleFlight``.
        """
        return self._flight.get_or_load(key, loader, ttl)

    def __contains__(self, key):
        now = self._clock()
        entry = self._store.get(key)
        if entry is None:
            return False
        return not is_expired(now, entry.deadline)

    def __len__(self):
        return len(self._store)

    @property
    def size(self):
        """Total size of every stored entry, expired ones included."""
        return sum(entry.size for entry in self._store.entries())

    # -- writes ----------------------------------------------------------

    def set(self, key, value, ttl=DEFAULT_TTL):
        """Store ``value`` for ``key`` with an optional per-entry TTL."""
        now = self._clock()
        effective_ttl = self._default_ttl if ttl is DEFAULT_TTL else ttl
        if effective_ttl is not None and effective_ttl < 0:
            raise ValueError("ttl must be non-negative or None")
        entry = Entry(
            key=key,
            value=value,
            size=self._entry_size(key, value),
            stored_at=now,
            deadline=deadline_for(now, effective_ttl),
        )
        self._store.put(entry)
        self._enforce_capacity(now)

    def delete(self, key):
        """Remove ``key`` if stored. Returns whether an entry was present."""
        if key not in self._store:
            return False
        self._store.discard(key)
        return True

    def clear(self):
        """Remove every stored entry."""
        self._store.clear()

    def purge_expired(self):
        """Remove every expired entry and return how many were removed."""
        return self._reclaim_expired(self._clock())

    # -- internals -------------------------------------------------------

    def _entry_size(self, key, value):
        if self._sizefn is None:
            return 1
        return self._sizefn(key, value)

    def _enforce_capacity(self, now):
        if self.size <= self._capacity:
            return
        self._reclaim_expired(now)
        while self.size > self._capacity and len(self._store) > 0:
            self._evict_one()

    def _reclaim_expired(self, now):
        removed = 0
        for key in self._store.keys():
            entry = self._store.get(key)
            if is_expired(now, entry.deadline):
                self._store.discard(key)
                self._stats.record_expiration()
                removed += 1
        return removed

    def _evict_one(self):
        key = self._store.eviction_key()
        if key is None:
            return
        self._store.discard(key)
        self._stats.record_eviction()

    # -- views -----------------------------------------------------------

    def keys(self):
        """Live keys in least-recently-used-first order."""
        return [key for key, _ in self.items()]

    def items(self):
        """Live ``(key, value)`` pairs in least-recently-used-first order."""
        now = self._clock()
        result = []
        for key in self._store:
            entry = self._store.get(key)
            if not is_expired(now, entry.deadline):
                result.append((key, entry.value))
        return result

    def snapshot(self):
        """A detached dict of live entries in least-recently-used-first order."""
        return dict(self.items())
