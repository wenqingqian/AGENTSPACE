"""Nearest-rank percentiles."""


def nearest_rank(ordered, percent):
    """Return the value at the nearest-rank position (1-based)."""
    rank = (percent * len(ordered) + 99) // 100
    if rank < 1:
        rank = 1
    return ordered[rank - 1]


def both_percentiles(latencies):
    """Return ``(p50, p95)`` from a single sorted copy."""
    ascending = sorted(latencies)
    return nearest_rank(ascending, 50), nearest_rank(ascending, 95)
