# Function specification

`clamp_int(v, lo, hi)` converts `v` via `int(v)`, treats smaller of `(lo, hi)` as lower bound and larger as upper bound, and clamps into that closed interval.

Standard library Python only; keep module path `app_logic.py`.
