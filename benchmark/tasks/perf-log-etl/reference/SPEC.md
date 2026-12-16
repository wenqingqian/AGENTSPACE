# logetl

`logetl` summarizes JSONL request logs. It is a single-file, dependency-free
analytics pass used by an internal dashboard.

## Public API

```python
from logetl import analyze

summary = analyze(path)   # path: str or os.PathLike
```

`path` points to a UTF-8 JSONL file with one JSON value per line. Missing files
raise `FileNotFoundError`; an invalid path type raises `TypeError`. Additional
keyword arguments are not part of the API.

## Input records

Each non-blank line is parsed independently with `json.loads`. A line is
ignored when it is blank, is not valid JSON, is not a JSON object, or does not
satisfy every rule below. A malformed line never aborts the analysis.

A record is valid only when all of these hold:

- `ts`: a `str` matching exactly `YYYY-MM-DDTHH:MM:SSZ` (20 ASCII characters,
  zero padded, UTC `Z` suffix) and naming a real calendar date and time.
  Seconds range from `00` to `59`; leap seconds and offsets are not accepted.
- `service`: a non-empty `str`.
- `status`: an `int` (not a `bool`) in the inclusive range `100` through `599`.
- `latency_ms`: an `int` (not a `bool`) greater than or equal to `0`.
- `endpoint`: a non-empty `str`.

All other keys are ignored. `null`, missing fields, floats such as `200.0`,
booleans and empty strings are invalid where a value is required.

Valid records are grouped by:

- `minute`: the first 16 characters of `ts`, e.g. `2026-03-01T00:04`;
- `service`;
- `status_class`: `"1xx"`, `"2xx"`, `"3xx"`, `"4xx"` or `"5xx"` from
  `status // 100`.

A record is an error when `status >= 500`.

## Percentiles

`p50_ms` and `p95_ms` use the exact nearest-rank definition over the group's
`latency_ms` values sorted ascending (1-based rank, no interpolation):

```
p50_rank = ceil(50 * n / 100) = (n + 1) // 2
p95_rank = ceil(95 * n / 100) = (95 * n + 99) // 100
value = sorted_latencies[rank - 1]
```

For example, sorted `[10, 20, 30, 40]` gives `p50_ms = 20` (rank 2) and
`p95_ms = 40` (rank 4); sorted `[1, 3, 5]` gives `p50_ms = 3` and
`p95_ms = 5`. A group always contains at least one record.

## Output

`analyze` returns a plain `dict` with exactly these keys:

```python
{
    "total": 123,                 # int, number of valid records
    "error_count": 7,             # int, valid records with status >= 500
    "error_rate_pct": 6,          # int percentage, see below
    "groups": [
        {
            "minute": "2026-03-01T00:04",
            "service": "api",
            "status_class": "2xx",
            "count": 4,
            "p50_ms": 120,
            "p95_ms": 480,
        },
        ...
    ],
    "top_endpoints": [
        {"endpoint": "/v1/items", "count": 42},
        ...
    ],
}
```

- `groups` contains one object per observed `(minute, service, status_class)`
  combination, sorted by `minute`, then `service`, then `status_class`
  (ascending, ordinary string comparison). `count` is the number of valid
  records in the group; `p50_ms` and `p95_ms` are integers.
- `top_endpoints` contains at most five objects, ordered by `count`
  descending, then `endpoint` ascending. Endpoint counts cover all valid
  records, not one group. When fewer than five endpoints exist, all are
  returned.
- `error_rate_pct` is `100 * error_count / total` rounded to the nearest
  integer, halves rounded up:
  `(200 * error_count + total) // (2 * total)`. It is `0` when `total == 0`.
- In that empty-input case `groups` and `top_endpoints` are empty lists.

All output values are integers or strings; no floats are returned.

## Example

Two valid lines:

```json
{"ts":"2026-03-01T00:04:05Z","service":"api","status":200,"latency_ms":10,"endpoint":"/a"}
{"ts":"2026-03-01T00:04:50Z","service":"api","status":500,"latency_ms":30,"endpoint":"/a"}
```

produce:

```python
{
    "total": 2,
    "error_count": 1,
    "error_rate_pct": 50,
    "groups": [
        {"minute": "2026-03-01T00:04", "service": "api", "status_class": "2xx",
         "count": 1, "p50_ms": 10, "p95_ms": 10},
        {"minute": "2026-03-01T00:04", "service": "api", "status_class": "5xx",
         "count": 1, "p50_ms": 30, "p95_ms": 30},
    ],
    "top_endpoints": [{"endpoint": "/a", "count": 2}],
}
```

## Performance contract

The dashboard analyzes files with hundreds of thousands of lines and must stay
responsive. Output described above is fixed and must be preserved exactly when
the implementation is optimized.
