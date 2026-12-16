"""Top endpoints by request count."""

import heapq


def top_endpoints(counts, limit=5):
    """Return the busiest endpoints as ``[{"endpoint": ..., "count": ...}]``."""
    best = heapq.nsmallest(
        limit, counts.items(), key=lambda item: (-item[1], item[0])
    )
    return [{"endpoint": name, "count": count} for name, count in best]
