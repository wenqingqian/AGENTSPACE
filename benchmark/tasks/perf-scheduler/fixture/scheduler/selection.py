"""Weighted interval scheduling."""

from .intervals import prepare


def _predecessor(order, i):
    """Largest j < i whose interval ends at or before interval i starts."""
    start = order[i].start
    j = i - 1
    while j >= 0 and order[j].end > start:
        j -= 1
    return j


def schedule(intervals):
    """Return the maximum-weight non-overlapping selection.

    See SPEC.md for the exact tie-break and the shape of the result.
    """
    items = prepare(intervals, require_unique_ids=True)
    if not items:
        return {"ids": [], "weight": 0, "count": 0}

    order = sorted(items, key=lambda item: (item.end, item.id))
    count = len(order)
    best = [0] * count
    take_flag = [False] * count

    for i in range(count):
        item = order[i]
        previous = _predecessor(order, i)
        take = item.weight + (best[previous] if previous >= 0 else 0)
        skip = best[i - 1] if i else 0
        if take > skip:
            best[i] = take
            take_flag[i] = True
        else:
            best[i] = skip

    selected = []
    i = count - 1
    while i >= 0:
        if take_flag[i]:
            selected.append(order[i].id)
            i = _predecessor(order, i)
        else:
            i -= 1
    selected.sort()

    return {"ids": selected, "weight": best[-1], "count": len(selected)}
