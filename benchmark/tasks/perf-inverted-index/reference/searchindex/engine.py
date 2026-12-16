"""Query entry point."""

from collections import Counter

from .ranking import select_top
from .scoring import add_postings
from .store import DocumentStore
from .tokenizer import tokenize


class Index:
    """A searchable collection of documents."""

    def __init__(self, documents):
        self._store = DocumentStore(documents)

    def __len__(self):
        return len(self._store)

    def search(self, query, limit=10):
        """Return matching doc ids ordered by score descending, then doc id."""
        if not isinstance(query, str):
            raise TypeError("query must be a string")
        if isinstance(limit, bool) or not isinstance(limit, int):
            raise TypeError("limit must be an integer")
        if limit < 0:
            raise ValueError("limit must not be negative")
        terms = tokenize(query)
        if not terms or limit == 0:
            return []

        scores = {}
        for term, weight in Counter(terms).items():
            postings = self._store.postings_for(term)
            if postings:
                add_postings(scores, postings, weight)
        return select_top(scores, limit)
