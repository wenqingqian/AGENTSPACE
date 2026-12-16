"""Tests for overlap analytics."""

import unittest

from scheduler import max_overlap


def iv(ident, start, end, weight=1):
    return {"id": ident, "start": start, "end": end, "weight": weight}


class MaxOverlapTests(unittest.TestCase):
    def test_empty(self):
        self.assertEqual(max_overlap([]), 0)

    def test_single(self):
        self.assertEqual(max_overlap([iv("a", 0, 5)]), 1)

    def test_touching_intervals_do_not_overlap(self):
        self.assertEqual(max_overlap([iv("a", 0, 5), iv("b", 5, 10)]), 1)

    def test_two_overlapping(self):
        self.assertEqual(max_overlap([iv("a", 0, 5), iv("b", 4, 10)]), 2)

    def test_nested(self):
        records = [iv("a", 0, 10), iv("b", 2, 8), iv("c", 3, 7)]
        self.assertEqual(max_overlap(records), 3)

    def test_shared_start(self):
        records = [iv("a", 0, 4), iv("b", 0, 4), iv("c", 0, 4), iv("d", 4, 8)]
        self.assertEqual(max_overlap(records), 3)

    def test_repeated_ids_are_allowed(self):
        records = [iv("same", 0, 5), iv("same", 2, 7)]
        self.assertEqual(max_overlap(records), 2)

    def test_separate_clusters(self):
        records = [
            iv("a", 0, 10),
            iv("b", 1, 9),
            iv("c", 2, 8),
            iv("d", 20, 30),
            iv("e", 21, 29),
        ]
        self.assertEqual(max_overlap(records), 3)


if __name__ == "__main__":
    unittest.main()
