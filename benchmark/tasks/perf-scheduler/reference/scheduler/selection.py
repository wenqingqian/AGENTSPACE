"""Weighted interval scheduling."""

from bisect import bisect_right

from .intervals import prepare


def schedule(intervals):
    """Return the maximum-weight non-overlapping selection.

    See SPEC.md for the exact tie-break and the shape of the result.
    """
    items = prepare(intervals, require_unique_ids=True)
    if not items:
        return {"ids": [], "weight": 0, "count": 0}

    order = sorted(items, key=lambda item: (item.end, item.id))
    count = len(order)
    ends = [item.end for item in order]
    best = [0] * count
    take_flag = bytearray(count)

    for i, item in enumerate(order):
        previous = bisect_right(ends, item.start, 0, i) - 1
        take = item.weight + (best[previous] if previous >= 0 else 0)
        skip = best[i - 1] if i else 0
        if take > skip:
            best[i] = take
            take_flag[i] = 1
        else:
            best[i] = skip

    selected = []
    i = count - 1
    while i >= 0:
        if take_flag[i]:
            selected.append(order[i].id)
            i = bisect_right(ends, order[i].start, 0, i) - 1
        else:
            i -= 1
    selected.sort()

    return {"ids": selected, "weight": best[-1], "count": len(selected)}
