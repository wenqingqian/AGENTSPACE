"""Nearest-rank percentiles."""


def nearest_rank(ordered, percent):
    """Return the value at the nearest-rank position (1-based)."""
    rank = (percent * len(ordered) + 99) // 100
    if rank < 1:
        rank = 1
    return ordered[rank - 1]


def group_percentiles(latencies):
    """Return ``(p50, p95)`` for one group."""
    ascending = sorted(latencies)
    p50 = nearest_rank(ascending, 50)
    ascending = sorted(latencies)
    p95 = nearest_rank(ascending, 95)
    return p50, p95
