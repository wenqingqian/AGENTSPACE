# searchindex

`searchindex` is a small, dependency-free document search library. It ranks
documents by how often the query terms occur in each document.

## Public API

```python
from searchindex import Index

index = Index(documents)          # documents: iterable of (doc_id, text)
results = index.search(query)     # -> list of doc_id strings
results = index.search(query, limit=5)
```

- `documents` is an iterable of `(doc_id, text)` pairs. It is consumed once.
  `doc_id` must be a non-empty `str` and unique within one index; `text` must be
  a `str`. Duplicate `doc_id` values raise `ValueError`, and malformed pairs
  raise `TypeError`.
- `len(index)` returns the number of indexed documents.
- `Index.search(query, limit=10)` accepts a `str` query and a non-negative
  `int` limit (booleans are rejected). A negative limit raises `ValueError`; a
  non-string query or non-integer limit raises `TypeError`.
- `limit=0` returns an empty list. `limit` larger than the number of matches
  returns every match.

## Tokenization

A term is a maximal run of ASCII letters `a-z` and digits `0-9` after the input
is lowercased. Every other character, including `_`, punctuation, whitespace and
non-ASCII letters, separates terms. Terms never contain uppercase letters and
are never empty.

Examples:

| input | terms |
| --- | --- |
| `"Hello, WORLD!"` | `["hello", "world"]` |
| `"foo_bar baz9"` | `["foo", "bar", "baz9"]` |
| `"abc123 x_y"` | `["abc123", "x", "y"]` |
| `"!!! ---"` | `[]` |

Document text and query strings are tokenized with exactly this rule.

## Scoring

For a query, let `q` be its list of terms (repetitions preserved). For a
document, let `f(term)` be the number of occurrences of `term` in the
document's term list. The document score is:

```
score = sum(f(term) for term in q)
```

Consequences:

- A repeated query term contributes its count once per occurrence in the query.
- Only documents with `score > 0` are matches. A query with no terms, or one
  made only of terms that no document contains, returns `[]`.
- Scores are integers; they are never exposed directly by the public API, only
  through the ordering of results.

## Result ordering

Matches are ordered by:

1. score, descending;
2. `doc_id`, ascending by ordinary string comparison, when scores are equal.

At most `limit` ids are returned. The default limit is `10`.

## Example

```python
docs = [("d1", "Cat cat dog"), ("d2", "dog dog"), ("d3", "cat")]
Index(docs).search("cat")
# d1 scores 2, d3 scores 1 -> ["d1", "d3"]
Index(docs).search("dog")
# d1 scores 1, d2 scores 2 -> ["d2", "d1"]
Index(docs).search("cat cat")
# d1 scores 4, d3 scores 2 -> ["d1", "d3"]
```

## Performance contract

The library is used for interactive search: constructing an `Index` from a
corpus may take proportionally longer, but repeated `search` calls must be
efficient. Behavior described above is fixed and must be preserved exactly when
the implementation is optimized.
