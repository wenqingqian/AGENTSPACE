"""Overlap analytics."""

import heapq

from .intervals import prepare


def max_overlap(intervals):
    """Return the largest number of intervals covering a common point.

    Intervals are visited in start order; a min-heap holds the ends of the
    intervals that are still active. Expired ends are discarded before the next
    start is considered.
    """
    items = prepare(intervals, require_unique_ids=False)
    if not items:
        return 0

    starts = sorted(items, key=lambda item: item.start)
    active_ends = []
    peak = 0
    for item in starts:
        while active_ends and active_ends[0] <= item.start:
            heapq.heappop(active_ends)
        heapq.heappush(active_ends, item.end)
        if len(active_ends) > peak:
            peak = len(active_ends)

    return peak
