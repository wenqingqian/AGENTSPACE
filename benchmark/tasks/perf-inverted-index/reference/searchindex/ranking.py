"""Result ordering."""

import heapq


def select_top(scores, limit):
    """Return at most ``limit`` doc ids ordered by score then doc id."""
    if limit <= 0 or not scores:
        return []
    best = heapq.nsmallest(
        limit, scores.items(), key=lambda item: (-item[1], item[0])
    )
    return [doc_id for doc_id, _score in best]
