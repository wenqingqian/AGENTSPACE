# scheduler

`scheduler` is a small, standard-library-only package for weighted interval
scheduling and overlap analytics. This document is the single source of truth
for its behavior.

## Interval records

Every API accepts an iterable of interval records. A record is a mapping with
these four required keys (additional keys are ignored):

| key      | type | meaning                                         |
|----------|------|-------------------------------------------------|
| `id`     | str  | non-empty identifier                            |
| `start`  | int  | inclusive start of the interval                 |
| `end`    | int  | exclusive end of the interval                   |
| `weight` | int  | non-negative weight                             |

Intervals are half-open: `[start, end)`. Two intervals `a` and `b` overlap
exactly when `a.start < b.end` and `b.start < a.end`. Intervals that only touch
at an endpoint (`a.end == b.start`) do not overlap.

Invalid input raises `ValueError`. A record is invalid when it is not a mapping,
is missing a required key, has a non-string or empty `id`, has a non-integer
`start`, `end` or `weight`, has `start >= end`, or has a negative `weight`.

`scheduler.schedule` additionally requires interval ids to be unique within the
call; a repeated id raises `ValueError`. `scheduler.max_overlap` does not use
ids or weights in its result and does not require ids to be unique; a repeated
id is valid for that call.

## `schedule(intervals) -> dict`

Chooses a set of pairwise non-overlapping intervals with the maximum possible
total weight.

Order the intervals by `(end, id)` ascending. For position `i` in that order,
let `p(i)` be the largest index `j < i` with `end[j] <= start[i]`, or `-1` when
there is no such index. Define `best[-1] = 0` and, for `i >= 0`:

```
take = weight[i] + best[p(i)]
skip = best[i - 1] if i > 0 else 0
best[i] = take if take > skip else skip
```

The strict comparison is the documented tie-break: when taking the interval at
position `i` does not strictly improve the best weight for the prefix ending at
`i`, the selection for that prefix is the one that omits it. Ties are therefore
resolved against the later position, and the `(end, id)` ordering makes "later"
mean later end and then larger id. For example, with `a = [0, 10)` weight 2 and
`b = [5, 15)` weight 2, `b` is omitted and the result is `["a"]`; with `z` and
`a` both `[0, 10)` weight 2, `z` is omitted and the result is `["a"]`. In
particular, an interval of weight zero never strictly improves a prefix and is
not selected by this rule.

The reported selection is reconstructed by walking positions from `n - 1` down
to `0`: take position `i` when `take > skip` as computed above and then continue
at `p(i)`; otherwise skip it and continue at `i - 1`. This procedure always
produces a maximum-weight non-overlapping selection, and it is deterministic.

The return value is a `dict` with exactly these fields:

| field    | type       | meaning                                         |
|----------|------------|-------------------------------------------------|
| `ids`    | list[str]  | selected ids, sorted ascending with ordinary Python string comparison |
| `weight` | int        | total weight of the selected intervals          |
| `count`  | int        | number of selected intervals (`len(ids)`)       |

For an empty input the result is `{"ids": [], "weight": 0, "count": 0}`.

## `max_overlap(intervals) -> int`

Returns the largest number of intervals that contain a single common point.
Because intervals are half-open, an interval ending at `t` and an interval
starting at `t` do not both cover `t`. An empty input returns `0`.

## Determinism

Both functions depend only on the values in the records: the order in which the
records are supplied does not change the result. No randomness, wall-clock
time, locale or environment state is used.
