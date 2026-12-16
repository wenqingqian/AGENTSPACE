"""Snapshot and iteration views."""

import unittest

from cachekit import Cache


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.cache = Cache(capacity=10)
        for key in ("a", "b", "c"):
            self.cache.set(key, key.upper())

    def test_keys_follow_insertion_order(self):
        self.assertEqual(self.cache.keys(), ["a", "b", "c"])

    def test_items_pair_keys_and_values(self):
        self.assertEqual(
            self.cache.items(),
            [("a", "A"), ("b", "B"), ("c", "C")],
        )

    def test_snapshot_returns_a_detached_dict(self):
        snapshot = self.cache.snapshot()
        self.assertEqual(snapshot, {"a": "A", "b": "B", "c": "C"})
        snapshot["d"] = "D"
        self.assertNotIn("d", self.cache)
        self.assertEqual(self.cache.keys(), ["a", "b", "c"])

    def test_deleted_entries_disappear_from_views(self):
        self.cache.delete("b")
        self.assertEqual(self.cache.keys(), ["a", "c"])
        self.assertEqual(self.cache.snapshot(), {"a": "A", "c": "C"})

    def test_clear_empties_views(self):
        self.cache.clear()
        self.assertEqual(self.cache.keys(), [])
        self.assertEqual(self.cache.items(), [])
        self.assertEqual(self.cache.snapshot(), {})


if __name__ == "__main__":
    unittest.main()
