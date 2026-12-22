# Account ledger helpers recovery

The module `core.py` implements pure account-balance helpers specified in `SPEC.md` (W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: add_balance(bal, acct, delta): return a NEW dict adding delta to acct balance (default 0) without mutating bal.
- **W2**: transfer(bal, src, dst, amount): if amount > 0, src != dst and src balance >= amount, return (new_bal, True) moving amount; else return (copy of bal, False).
- **W3**: apply_idempotent(bal, seen, tx_id, acct, delta): if tx_id already in seen return (dict copy, set copy) unchanged; else apply add_balance and add tx_id to new set.
- **W4**: net_change(entries): sum of integer 'delta' values across list of dicts (empty -> 0).
- **W5**: fmt_cents(cents): format integer cents as decimal string ('12.34', '-0.05', '0.00').

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
