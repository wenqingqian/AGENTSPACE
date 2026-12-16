# cachekit

A small TTL + LRU cache with size accounting and single-flight loading.
Python 3.8+, standard library only.

The complete behavior contract is in [SPEC.md](SPEC.md). The implementation
is the `cachekit` package; `tests/` holds a visible test suite.

## Layout

```
cachekit/
  backend.py   Cache and Entry
  loader.py    per-key single-flight loading
  lru.py       ordered storage and eviction candidate
  stats.py     cumulative counters
  ttl.py       clock, deadlines, expiry
tests/
  ...
```

## Usage

```python
from cachekit import Cache

cache = Cache(capacity=100, ttl=30)
cache.set("answer", 42)
cache.get("answer")                 # 42
cache.get_or_load("config", load_config)

cache.stats.hits                    # live lookups
cache.purge_expired()               # drop expired entries now
```

Inject a clock to make expiry deterministic:

```python
cache = Cache(capacity=10, clock=lambda: 100.0)
```

## Tests

```
python3 -m unittest discover -s tests -v
```
