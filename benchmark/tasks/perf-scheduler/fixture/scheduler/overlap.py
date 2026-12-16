"""Overlap analytics."""

from .intervals import prepare


def max_overlap(intervals):
    """Return the largest number of intervals covering a common point.

    Sweep over interval starts and ends. Finished intervals are filtered out of
    the active list before each event is applied.
    """
    items = prepare(intervals, require_unique_ids=False)
    if not items:
        return 0

    events = []
    for item in items:
        events.append((item.start, 1, item.end))
        events.append((item.end, -1, item.end))
    events.sort(key=lambda event: (event[0], event[1]))

    active = []
    peak = 0
    for time, delta, end in events:
        active = [value for value in active if value > time]
        if delta == 1:
            active.append(end)
            if len(active) > peak:
                peak = len(active)

    return peak
