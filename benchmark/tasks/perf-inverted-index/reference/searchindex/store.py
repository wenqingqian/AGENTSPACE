"""Document storage and the inverted index for one corpus."""

from collections import Counter

from .tokenizer import tokenize


class DocumentStore:
    """Validates the corpus and builds a term -> (doc_id, frequency) index."""

    def __init__(self, documents):
        postings = {}
        count = 0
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
            count += 1

            for term, frequency in Counter(tokenize(text)).items():
                entry = postings.get(term)
                if entry is None:
                    postings[term] = [(doc_id, frequency)]
                else:
                    entry.append((doc_id, frequency))

        self._postings = postings
        self._count = count

    def __len__(self):
        return self._count

    def postings_for(self, term):
        """Return ``[(doc_id, frequency), ...]`` for one term."""
        return self._postings.get(term, ())
