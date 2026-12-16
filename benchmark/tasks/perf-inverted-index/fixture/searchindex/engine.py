"""Query entry point."""

from .ranking import select_top
from .scoring import score_document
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

        scored = []
        for doc_id, text in self._store.iter_documents():
            score = score_document(text, terms)
            if score > 0:
                scored.append((score, doc_id))
        return select_top(scored, limit)
