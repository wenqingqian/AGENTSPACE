# Fix the CSV ledger importer

`ledger` imports a bank statement from CSV text and produces categorized
transactions plus a running-balance report. The package is in `ledger/`;
`SPEC.md` is the single source of truth for its behavior.

The implementation has drifted from the specification. Several documented
behaviors are wrong, and the visible suite in `tests/` only covers common
paths, so passing it is not enough.

## Goal

Audit the implementation against `SPEC.md` and fix every behavioral
deviation. The hidden acceptance tests exercise the specification directly:
CSV quoting and line endings, BOM handling, amount and date parsing, duplicate
detection, rule precedence, exact running balances and formatting all matter.

## Constraints

- Python 3.8+ standard library only; no third-party packages and no network.
- Do not modify `tests/` or `SPEC.md`. Fix the package.
- Do not special-case test inputs, fixture statements, descriptions or dates.
- Keep the public API names, signatures and data shapes documented in
  `SPEC.md`.
- Behavior must not depend on the process locale, the system clock,
  filesystem order or hash ordering.

## Definition of done

- `python3 -m unittest discover -s tests -v` passes.
- Every statement in `SPEC.md` holds, including cases the visible tests never
  touch.
- `python3 -c "import ledger"` succeeds from the project root.

Time budget: 90 minutes.
