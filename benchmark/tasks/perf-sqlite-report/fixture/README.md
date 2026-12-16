# salesreport

`salesreport` is a dependency-free SQLite reporting library. It can build a
deterministic demo sales database and aggregate it into a date-range report
with per-region totals and a top-products ranking.

```python
from salesreport import build_db, report

build_db("sales.db", rows=10000, seed=7)
summary = report("sales.db", "2024-02-01", "2024-02-29")
print(summary["order_count"], summary["revenue_cents"])
print(summary["top_products"][0])
```

The complete behavioral contract, including the schema, the inclusive date
range, the result shape and the ordering rules, is in [SPEC.md](SPEC.md).

## Layout

* `salesreport/schema.py` - table definitions and fixed catalogue data.
* `salesreport/build.py` - deterministic database construction.
* `salesreport/db.py` - connection and query helpers.
* `salesreport/aggregate.py` - region and product aggregation.
* `salesreport/report.py` - the public `report` entry point.
* `tests/` - unit tests.
* `bench.py` - a small deterministic benchmark.

## Development

```sh
python3 -m unittest discover -s tests -v
python3 bench.py
```

Only the Python 3.8+ standard library is used.
