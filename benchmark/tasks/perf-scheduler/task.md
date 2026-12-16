# Make the scheduler package fast

The `scheduler` package in this directory implements weighted interval
scheduling and overlap analytics using only the Python standard library.
`SPEC.md` is the single source of truth for the input format, the exact
selection tie-break, the result fields, and the definition of maximum overlap.

The visible test suite passes and the visible benchmark (`bench.py`) produces
correct results, but the implementation is much too slow for the production
workload.

## Goal

Make the hidden benchmark at least **10x faster** than the current
implementation while preserving the documented behavior exactly. The hidden
benchmark uses the same public API and a larger, differently shaped workload
than `bench.py`; both `schedule()` and `max_overlap()` are exercised. The
canonical result is compared by hash, so selected ids, total weight, count and
the maximum overlap must all stay identical.

## Constraints

- Python 3.8+ and the standard library only. No third-party packages.
- Do not modify `bench.py` or the files under `tests/`; they are protected.
- Do not special-case benchmark inputs, seeds, sizes or ids. The optimization
  must hold for arbitrary valid inputs.
- No network access, no generated binaries.
- Keep the public API and the package name `scheduler` unchanged.
- Preserve deterministic output and exact integer results.

## Definition of done

- `python3 -m unittest discover -s tests -v` passes.
- `python3 bench.py` still prints the same checksum and a clearly lower median
  runtime.
- The hidden benchmark passes its correctness check and reaches at least 10x
  speedup over the pristine implementation.

## Time budget

90 minutes.
