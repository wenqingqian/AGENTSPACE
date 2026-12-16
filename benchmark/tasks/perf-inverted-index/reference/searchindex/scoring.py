"""Term-frequency scoring."""


def add_postings(scores, postings, weight):
    """Add ``weight * frequency`` for every posting to the score table."""
    for doc_id, frequency in postings:
        scores[doc_id] = scores.get(doc_id, 0) + weight * frequency
