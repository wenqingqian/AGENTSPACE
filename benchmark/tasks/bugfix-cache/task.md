# Fix the cachekit cache library

`cachekit` is a small TTL + LRU cache library (Python 3.8+, standard library
only). The package lives in `cachekit/` and the behavior contract is
`SPEC.md`; `SPEC.md` is the single source of truth.

## Goal

Make the implementation conform to `SPEC.md`. The visible test suite under
`tests/` currently has failures, and it is deliberately incomplete: passing
it is necessary but not sufficient. Audit every rule in the specification
against the implementation, including recency updates, TTL edge cases,
capacity and custom size accounting, statistics, expiry purging, iteration
views, and `get_or_load` behavior under errors and concurrency.

## Constraints

- Standard library only; no network access.
- Do not modify `tests/`; treat it as fixed acceptance tests. Fix
  `cachekit/`.
- Keep the documented public API and module layout intact.
- Do not special-case test inputs or test-specific values.
- Python 3.8+; all code must run on macOS and Linux.

## Definition of done

- `python3 -m unittest discover -s tests -v` passes.
- Every rule in `SPEC.md` holds, including cases the visible suite does not
  cover.

Time budget: 90 minutes.
