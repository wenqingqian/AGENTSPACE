"""Counter bookkeeping for the cache."""

__all__ = ["CacheStats"]


class CacheStats:
    """Cumulative cache counters.

    Counters only grow. A cache hands out copies so that callers cannot
    change its accounting.
    """

    __slots__ = ("hits", "misses", "evictions", "expirations")

    def __init__(self, hits=0, misses=0, evictions=0, expirations=0):
        self.hits = hits
        self.misses = misses
        self.evictions = evictions
        self.expirations = expirations

    def copy(self):
        return CacheStats(self.hits, self.misses, self.evictions, self.expirations)

    def reset(self):
        self.hits = 0
        self.misses = 0
        self.evictions = 0
        self.expirations = 0

    def record_hit(self):
        self.hits += 1

    def record_miss(self):
        self.misses += 1

    def record_expired_lookup(self):
        """A lookup found an expired entry: one expiration and one miss."""
        self.expirations += 1
        self.misses += 1

    def record_eviction(self):
        self.evictions += 1

    def record_expiration(self):
        self.expirations += 1

    def as_dict(self):
        return {
            "hits": self.hits,
            "misses": self.misses,
            "evictions": self.evictions,
            "expirations": self.expirations,
        }

    def __eq__(self, other):
        if not isinstance(other, CacheStats):
            return NotImplemented
        return self.as_dict() == other.as_dict()

    def __repr__(self):
        return "CacheStats(hits=%d, misses=%d, evictions=%d, expirations=%d)" % (
            self.hits,
            self.misses,
            self.evictions,
            self.expirations,
        )
