# ETL row pipeline recovery

The module `core.py` implements row-processing helpers specified in `SPEC.md` (5 milestones W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: dedupe_rows(rows): remove duplicate items keeping first-seen order (works for hashable or dict items via equality).
- **W2**: to_iso_date(s): convert 'YYYYMMDD' or 'YYYY/MM/DD' or 'YYYY-MM-DD' to zero-padded 'YYYY-MM-DD'; return None for invalid calendar dates or non-strings.
- **W3**: parse_cents(amount): convert decimal money string like '12.34', '7', '-3.5' to integer cents (1234, 700, -350); return None on invalid text.
- **W4**: split_valid(records): given dicts with 'id' and 'ok', return tuple (valid_ids_in_order, dropped_ids_in_order).
- **W5**: summary_line(total_cents, count): format string f'count={count} total={whole}.{frac:02d}' for integer cents total (e.g. 1250 cents, 3 -> 'count=3 total=12.50', negative cents with minus sign).

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
