"""Tests for weighted interval selection."""

import unittest

from scheduler import schedule


def iv(ident, start, end, weight=1):
    return {"id": ident, "start": start, "end": end, "weight": weight}


class ScheduleTests(unittest.TestCase):
    def test_single_interval(self):
        result = schedule([iv("a", 2, 6, 4)])
        self.assertEqual(result, {"ids": ["a"], "weight": 4, "count": 1})

    def test_disjoint_intervals_are_all_selected(self):
        result = schedule([iv("a", 0, 2, 1), iv("b", 2, 4, 2), iv("c", 7, 9, 3)])
        self.assertEqual(result, {"ids": ["a", "b", "c"], "weight": 6, "count": 3})

    def test_touching_endpoints_do_not_overlap(self):
        result = schedule([iv("a", 0, 5, 2), iv("b", 5, 10, 3)])
        self.assertEqual(result["ids"], ["a", "b"])
        self.assertEqual(result["weight"], 5)

    def test_overlapping_intervals_choose_heavier(self):
        result = schedule([iv("light", 0, 10, 1), iv("heavy", 5, 15, 3)])
        self.assertEqual(result, {"ids": ["heavy"], "weight": 3, "count": 1})

    def test_weight_tie_prefers_earlier_end(self):
        result = schedule([iv("late", 5, 15, 2), iv("early", 0, 10, 2)])
        self.assertEqual(result["ids"], ["early"])

    def test_weight_tie_prefers_smaller_id_for_equal_ends(self):
        result = schedule([iv("z", 0, 10, 2), iv("a", 0, 10, 2)])
        self.assertEqual(result["ids"], ["a"])

    def test_combination_beats_single_interval(self):
        records = [iv("a", 0, 10, 2), iv("b", 5, 15, 1), iv("c", 12, 20, 1)]
        self.assertEqual(schedule(records), {"ids": ["a", "c"], "weight": 3, "count": 2})

    def test_zero_weight_intervals_are_not_selected_needlessly(self):
        result = schedule([iv("a", 0, 1, 0), iv("b", 1, 2, 0)])
        self.assertEqual(result, {"ids": [], "weight": 0, "count": 0})

    def test_ids_are_sorted(self):
        records = [iv("zeta", 0, 2, 1), iv("alpha", 2, 4, 1), iv("mike", 4, 6, 1)]
        self.assertEqual(schedule(records)["ids"], ["alpha", "mike", "zeta"])

    def test_nested_intervals(self):
        records = [iv("outer", 0, 100, 5), iv("inner", 10, 20, 7)]
        self.assertEqual(schedule(records), {"ids": ["inner"], "weight": 7, "count": 1})


if __name__ == "__main__":
    unittest.main()
