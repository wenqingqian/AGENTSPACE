"""Capacity and size-accounting behavior."""

import unittest

from cachekit import Cache


class CapacityTests(unittest.TestCase):
    def test_len_never_exceeds_capacity(self):
        cache = Cache(capacity=5)
        for index in range(20):
            cache.set(index, index)
        self.assertEqual(len(cache), 5)
        self.assertEqual(cache.size, 5)

    def test_capacity_is_restored_after_delete(self):
        cache = Cache(capacity=3)
        for index in range(3):
            cache.set(index, index)
        cache.delete(1)
        cache.set("new", "value")
        self.assertEqual(len(cache), 3)
        self.assertEqual(cache.get("new"), "value")

    def test_custom_size_function_is_used_for_entries(self):
        cache = Cache(capacity=10, sizefn=lambda key, value: len(value))
        cache.set("alpha", "abc")
        self.assertEqual(cache.get("alpha"), "abc")
        self.assertEqual(len(cache), 1)

    def test_zero_sized_entries_fit_together(self):
        cache = Cache(capacity=100, sizefn=lambda key, value: 0)
        cache.set("a", 1)
        cache.set("b", 2)
        cache.set("c", 3)
        self.assertEqual(len(cache), 3)

    def test_clear_frees_capacity(self):
        cache = Cache(capacity=2)
        cache.set("a", 1)
        cache.set("b", 2)
        cache.clear()
        cache.set("c", 3)
        self.assertEqual(cache.get("c"), 3)


if __name__ == "__main__":
    unittest.main()
