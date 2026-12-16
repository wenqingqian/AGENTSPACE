"""Result ordering."""


def select_top(scored, limit):
    """Return at most ``limit`` doc ids ordered by score then doc id."""
    ordered = sorted(scored, key=lambda item: (-item[0], item[1]))
    return [doc_id for _score, doc_id in ordered[:limit]]
