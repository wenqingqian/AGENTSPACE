"""Document storage for one index."""


class DocumentStore:
    """Keeps the corpus in insertion order and validates document ids."""

    def __init__(self, documents):
        pairs = []
        seen = set()
        for item in documents:
            try:
                doc_id, text = item
            except (TypeError, ValueError):
                raise TypeError("each document must be a (doc_id, text) pair")
            if not isinstance(doc_id, str):
                raise TypeError("doc_id must be a string")
            if not doc_id:
                raise ValueError("doc_id must not be empty")
            if not isinstance(text, str):
                raise TypeError("text must be a string")
            if doc_id in seen:
                raise ValueError("duplicate doc_id: %r" % (doc_id,))
            seen.add(doc_id)
            pairs.append((doc_id, text))
        self._documents = pairs

    def __len__(self):
        return len(self._documents)

    def iter_documents(self):
        """Yield ``(doc_id, text)`` pairs."""
        return iter(self._documents)
