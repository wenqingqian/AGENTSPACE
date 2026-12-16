"""Basic set/get/delete behavior."""

import unittest

from cachekit import Cache


class BasicCacheTests(unittest.TestCase):
    def setUp(self):
        self.cache = Cache(capacity=10)

    def test_set_and_get(self):
        self.cache.set("alpha", 1)
        self.assertEqual(self.cache.get("alpha"), 1)

    def test_missing_key_returns_none(self):
        self.assertIsNone(self.cache.get("absent"))

    def test_missing_key_returns_default(self):
        self.assertEqual(self.cache.get("absent", 7), 7)

    def test_overwrite_updates_value(self):
        self.cache.set("alpha", 1)
        self.cache.set("alpha", 2)
        self.assertEqual(self.cache.get("alpha"), 2)
        self.assertEqual(len(self.cache), 1)

    def test_delete_reports_presence(self):
        self.cache.set("alpha", 1)
        self.assertTrue(self.cache.delete("alpha"))
        self.assertFalse(self.cache.delete("alpha"))
        self.assertIsNone(self.cache.get("alpha"))

    def test_contains_tracks_entries(self):
        self.cache.set("alpha", 1)
        self.assertIn("alpha", self.cache)
        self.cache.delete("alpha")
        self.assertNotIn("alpha", self.cache)

    def test_clear_removes_everything(self):
        self.cache.set("alpha", 1)
        self.cache.set("beta", 2)
        self.cache.clear()
        self.assertEqual(len(self.cache), 0)
        self.assertEqual(self.cache.keys(), [])

    def test_capacity_must_be_positive(self):
        with self.assertRaises(ValueError):
            Cache(capacity=0)

    def test_negative_ttl_is_rejected(self):
        with self.assertRaises(ValueError):
            Cache(capacity=4, ttl=-1)
        with self.assertRaises(ValueError):
            self.cache.set("alpha", 1, ttl=-1)

    def test_stats_start_at_zero(self):
        stats = self.cache.stats
        self.assertEqual(
            (stats.hits, stats.misses, stats.evictions, stats.expirations),
            (0, 0, 0, 0),
        )


if __name__ == "__main__":
    unittest.main()
