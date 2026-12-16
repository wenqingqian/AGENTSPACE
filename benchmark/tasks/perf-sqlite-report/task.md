# Make the sales report fast

`salesreport` is a small, dependency-free SQLite reporting library. It builds a
deterministic sales database and aggregates it into a date-range report with
per-region totals and a top-products ranking. The complete behavioral contract,
including the schema, date-range rules and result ordering, is in `SPEC.md`.

```python
from salesreport import build_db, report

build_db("sales.db", rows=10000, seed=7)
summary = report("sales.db", "2024-02-01", "2024-02-29")
```

The current implementation is correct but slow: it opens a new database
connection for every order it inspects, issues one product query per line item,
and re-scans the same Python lists once per region. The visible `bench.py`
shows the cost on a modest data set.

## Goal

Make the hidden benchmark at least **10x faster** than the current
implementation while preserving the documented behavior exactly. The hidden
workload builds a larger database with a different seed and date range, then
measures `report` only: database construction happens before timing, and the
same database content is used for the pristine and candidate measurements. The
canonical report is hashed and compared against the pristine implementation on
every run.

Correctness is the first requirement: the inclusive date boundaries, order and
line-item counts, integer-cent revenue, per-region ordering, top-product
tie-breaking and the exact result shape must match `SPEC.md` exactly. All
numeric output is integer; no floating-point values may appear.

## Constraints

- Python 3.8+ standard library only; no third-party packages, no network.
- Do not modify `bench.py` or the files under `tests/` (protected files).
- Do not special-case benchmark inputs, seeds, database sizes or date ranges.
- Keep the public API (`build_db`, `build_demo_db`, `report`) and the database
  schema exactly as documented; internal modules may be rewritten.
- `python3 -m unittest discover -s tests -v` and `python3 bench.py` must keep
  working.

## Definition of done

- The visible suite passes.
- The hidden workload's canonical output hash matches the pristine
  implementation on every run.
- The hidden benchmark reports at least 10x lower median `report` runtime.
- Only source files under the project are changed; no caches or generated
  artifacts are left behind.

Time budget: about 90 minutes.
