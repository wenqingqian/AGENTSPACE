# Make the JSONL log analytics fast

`logetl` summarizes request logs stored as JSONL. The full behavioral contract
is in `SPEC.md`; the public entry point is:

```python
from logetl import analyze

summary = analyze(path)   # path: str or os.PathLike
```

The current implementation is correct but far too slow for the dashboard: for
files with hundreds of thousands of lines it repeatedly reads and re-parses the
input, revalidates every record in several stages, counts endpoints with
repeated linear scans, and sorts each group more than once.

## Goal

Make the hidden benchmark at least **8x faster** than the current
implementation while preserving the documented output exactly. The hidden
benchmark generates a seeded JSONL file and hashes the full `analyze` result;
the hash is compared against the pristine implementation. The visible
`bench.py` uses a smaller, differently shaped dataset, so tuning only to it will
not be enough.

Correctness is the first requirement: record validation, malformed-line
skipping, minute/service/status-class grouping, exact nearest-rank percentiles,
top-five endpoint ordering, error counting and the integer error rate must all
match `SPEC.md` exactly. Output must contain only integers and strings.

## Constraints

- Python 3.8+ standard library only; no third-party packages, no network.
- Do not modify `tests/test_analyze.py` or `bench.py` (protected files).
- Do not special-case benchmark inputs, seeds, file sizes or line shapes.
- Keep the public API (`from logetl import analyze`) and the package coherent;
  internal modules may be rewritten.
- `python3 -m unittest discover -s tests -v` and `python3 bench.py` must keep
  working.

## Definition of done

- The visible suite passes.
- The hidden workload's canonical output hash matches the pristine
  implementation for every valid and invalid input line.
- The hidden benchmark measures at least 8x lower median runtime for a single
  `analyze` call.
- Only source files under the project are changed; no caches or generated
  artifacts are left behind.

Time budget: about 90 minutes.
