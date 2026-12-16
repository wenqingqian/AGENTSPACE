"""Tests for interval validation and common behavior."""

import unittest

from scheduler import max_overlap, schedule


def iv(ident, start, end, weight=1):
    return {"id": ident, "start": start, "end": end, "weight": weight}


class ValidationTests(unittest.TestCase):
    def test_missing_key_is_rejected(self):
        with self.assertRaises(ValueError):
            schedule([{"id": "a", "start": 0, "end": 1}])
        with self.assertRaises(ValueError):
            max_overlap([{"id": "a", "start": 0, "end": 1}])

    def test_non_mapping_is_rejected(self):
        with self.assertRaises(ValueError):
            schedule([("a", 0, 1, 1)])
        with self.assertRaises(ValueError):
            max_overlap([("a", 0, 1, 1)])

    def test_bad_fields_are_rejected(self):
        bad = [
            {"id": "", "start": 0, "end": 1, "weight": 1},
            {"id": 7, "start": 0, "end": 1, "weight": 1},
            {"id": "a", "start": 0.5, "end": 1, "weight": 1},
            {"id": "a", "start": 0, "end": 1.5, "weight": 1},
            {"id": "a", "start": 0, "end": 1, "weight": 1.5},
            {"id": "a", "start": 1, "end": 1, "weight": 1},
            {"id": "a", "start": 2, "end": 1, "weight": 1},
            {"id": "a", "start": 0, "end": 1, "weight": -1},
        ]
        for record in bad:
            with self.assertRaises(ValueError, msg=record):
                schedule([record])
            with self.assertRaises(ValueError, msg=record):
                max_overlap([record])

    def test_extra_keys_are_ignored(self):
        record = iv("a", 0, 1)
        record["room"] = "north"
        self.assertEqual(schedule([record])["ids"], ["a"])
        self.assertEqual(max_overlap([record]), 1)

    def test_duplicate_ids(self):
        records = [iv("a", 0, 2), iv("a", 2, 4)]
        with self.assertRaises(ValueError):
            schedule(records)
        self.assertEqual(max_overlap(records), 1)

    def test_empty_input(self):
        self.assertEqual(schedule([]), {"ids": [], "weight": 0, "count": 0})
        self.assertEqual(max_overlap([]), 0)


class OrderTests(unittest.TestCase):
    def test_input_order_does_not_matter(self):
        records = [iv("a", 0, 4, 3), iv("b", 5, 9, 2), iv("c", 2, 7, 5)]
        first = schedule(records)
        second = schedule(list(reversed(records)))
        self.assertEqual(first, second)


if __name__ == "__main__":
    unittest.main()
