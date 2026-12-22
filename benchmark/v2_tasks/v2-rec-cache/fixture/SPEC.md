# Cache policy helpers recovery

The module `core.py` holds cache-policy pure helpers described in `SPEC.md` (W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: lru_touch(order, key): return a NEW list with key moved to the END (most recently used), other keys keeping relative order.
- **W2**: is_expired(now, expires_at): True when expires_at is not None and now >= expires_at, else False.
- **W3**: evict_to_fit(store, order, max_size): return tuple (new_store_dict, new_order_list, evicted_keys_list) evicting from front of order until len(store) <= max_size.
- **W4**: hit_rate(hits, misses): float hits/(hits+misses), returning 0.0 when both are 0.
- **W5**: entries_sorted(store): return list of (key, value) tuples sorted by key ascending.

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
