# Fix the durable job queue

`taskqueue` is a small durable, file-backed job queue written in Python. Jobs
survive process restarts and the queue offers at-least-once delivery, leases,
retries, priorities, deduplication and a dead-letter state. The package is in
`taskqueue/`; `SPEC.md` is the single source of truth for its behavior.

The implementation has drifted from the specification. Several documented
behaviors are wrong, and the visible suite in `tests/` only covers the basic
paths, so passing it is not enough.

## Goal

Audit the implementation against `SPEC.md` and fix every behavioral
deviation. The hidden acceptance tests exercise the specification directly:
transaction ordering, leasing, recovery, retries, deduplication, statistics,
and the public helpers all matter.

## Constraints

- Python 3.8+ standard library only; no third-party packages and no network.
- Do not modify `tests/` or `SPEC.md`. Fix the package.
- Do not special-case test inputs, clock values, job payloads or identifiers.
- Keep the public API names, signatures and data shapes documented in
  `SPEC.md`.
- The queue must remain deterministic: all time comes from the injected clock,
  never from the wall clock, and no code may sleep.

## Definition of done

- `python3 -m unittest discover -s tests -v` passes.
- Every statement in `SPEC.md` holds, including cases the visible tests never
  touch.
- `python3 -c "import taskqueue"` succeeds from the project root.

Time budget: 90 minutes.
