"""Statistics behavior."""

import unittest

from cachekit import Cache

from support import FakeClock


class StatsTests(unittest.TestCase):
    def test_hits_and_misses_are_counted(self):
        cache = Cache(capacity=4)
        cache.set("a", 1)
        self.assertEqual(cache.get("a"), 1)
        self.assertIsNone(cache.get("missing"))
        stats = cache.stats
        self.assertEqual(
            (stats.hits, stats.misses, stats.evictions, stats.expirations),
            (1, 1, 0, 0),
        )

    def test_expired_lookup_counts_as_miss(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", 1, ttl=5)
        clock.now = 50.0
        self.assertIsNone(cache.get("k"))
        stats = cache.stats
        self.assertEqual(stats.hits, 0)
        self.assertEqual(stats.misses, 1)
        self.assertEqual(stats.expirations, 1)

    def test_stats_returns_a_copy(self):
        cache = Cache(capacity=4)
        cache.get("missing")
        stats = cache.stats
        stats.hits = 99
        self.assertEqual(cache.stats.hits, 0)
        self.assertEqual(cache.stats.misses, 1)

    def test_reset_stats(self):
        cache = Cache(capacity=4)
        cache.get("missing")
        cache.reset_stats()
        stats = cache.stats
        self.assertEqual(
            (stats.hits, stats.misses, stats.evictions, stats.expirations),
            (0, 0, 0, 0),
        )


if __name__ == "__main__":
    unittest.main()
