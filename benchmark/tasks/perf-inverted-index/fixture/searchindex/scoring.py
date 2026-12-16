"""Term-frequency scoring."""

from .tokenizer import tokenize


def score_document(text, query_terms):
    """Score one document against the query term list."""
    tokens = tokenize(text)
    score = 0
    for term in query_terms:
        score += tokens.count(term)
    return score
