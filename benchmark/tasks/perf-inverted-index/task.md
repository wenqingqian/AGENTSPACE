# Make the document index fast

`searchindex` is a small, dependency-free document search library. The full
behavioral contract is in `SPEC.md`; the public entry point is:

```python
from searchindex import Index

index = Index(documents)          # documents: iterable of (doc_id, text)
results = index.search(query, limit=10)
```

The current implementation is correct but far too slow for interactive use: a
corpus of a few thousand documents makes every search redo a large amount of
work, and latency grows linearly with corpus size.

## Goal

Make the hidden benchmark at least **10x faster** than the current
implementation while preserving the documented behavior exactly. The hidden
benchmark builds an index over a seeded corpus and runs a batch of seeded
queries; its results are hashed and compared against the pristine
implementation. The visible `bench.py` uses a different, smaller dataset, so
tuning only to it will not be enough.

Correctness is the first requirement: tokenization, scoring, ordering, the
default and explicit limits, empty/unknown query handling, duplicate document
ids and argument validation must behave exactly as `SPEC.md` states. No floats
are needed anywhere in the public API.

## Constraints

- Python 3.8+ standard library only; no third-party packages, no network.
- Do not modify `tests/test_search.py` or `bench.py` (protected files).
- Do not special-case benchmark inputs, seeds, corpus sizes or query shapes.
- Keep the public API (`Index`, `search`, `len(index)`) and module layout
  coherent; internal modules may be rewritten.
- `python3 -m unittest discover -s tests -v` and `python3 bench.py` must keep
  working.

## Definition of done

- The visible suite passes.
- The hidden workload's output hash matches the pristine implementation for
  every query.
- The hidden benchmark measures at least 10x lower median runtime, with the
  index build included in the workload.
- Only source files under the project are changed; no caches or generated
  artifacts are left behind.

Time budget: about 90 minutes.
