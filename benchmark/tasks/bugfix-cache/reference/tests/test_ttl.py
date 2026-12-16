"""TTL and expiry behavior."""

import unittest

from cachekit import Cache

from support import FakeClock


class TTLTests(unittest.TestCase):
    def test_entry_expires_after_ttl(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v", ttl=10)
        clock.now = 50.0
        self.assertIsNone(cache.get("k"))
        self.assertNotIn("k", cache)

    def test_entry_is_live_before_deadline(self):
        clock = FakeClock(100.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v", ttl=10)
        clock.now = 109.0
        self.assertEqual(cache.get("k"), "v")

    def test_entry_expires_at_deadline(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v", ttl=10)
        clock.now = 10.0
        self.assertIsNone(cache.get("k"))
        self.assertNotIn("k", cache)

    def test_no_ttl_never_expires(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v")
        clock.now = 10**9
        self.assertEqual(cache.get("k"), "v")

    def test_purge_expired_removes_only_expired(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=8, clock=clock)
        cache.set("short", 1, ttl=5)
        cache.set("long", 2, ttl=50)
        clock.now = 6.0
        self.assertEqual(cache.purge_expired(), 1)
        self.assertEqual(cache.get("long"), 2)
        self.assertEqual(cache.stats.expirations, 1)

    def test_purge_expired_returns_zero_when_nothing_expired(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v", ttl=50)
        clock.now = 10.0
        self.assertEqual(cache.purge_expired(), 0)

    def test_contains_is_false_for_expired_entries(self):
        clock = FakeClock(0.0)
        cache = Cache(capacity=4, clock=clock)
        cache.set("k", "v", ttl=5)
        clock.now = 50.0
        self.assertNotIn("k", cache)


if __name__ == "__main__":
    unittest.main()
