# Config merge compiler recovery

The module `core.py` compiles layered configuration dictionaries per `SPEC.md` (milestones W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: deep_merge(base, over): recursively merge nested dicts into a NEW dict without mutating inputs; non-dict override wins.
- **W2**: coerce_value(s): 'true'->True, 'false'->False (lowercase exact), integer strings like '-7'->int, otherwise unchanged string.
- **W3**: get_path(cfg, dotted): fetch nested value for dot-separated path ('db.host'), returning None when any segment is missing or non-dict.
- **W4**: apply_kv(cfg, items): given list of 'dotted.path=value' strings return a NEW dict copy with values coerced via coerce_value and nested dicts created as needed.
- **W5**: redact(cfg): return a new nested dict replacing values of keys named 'password' or 'secret' at any depth with '***'.

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
