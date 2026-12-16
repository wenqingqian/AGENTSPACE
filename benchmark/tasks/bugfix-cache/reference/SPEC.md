# cachekit specification

`cachekit` is a small in-memory cache for Python 3.8+ built only from the
standard library. This file is the single source of truth for its behavior.
The implementation lives in the `cachekit` package; the tests in `tests/` are
examples, not a complete statement of the contract.

## Package layout

| Module | Responsibility |
| --- | --- |
| `cachekit/backend.py` | `Cache` and `Entry`: public operations, capacity, views |
| `cachekit/lru.py` | `LRUStore`: ordered entry storage and eviction candidate |
| `cachekit/stats.py` | `CacheStats`: cumulative counters |
| `cachekit/ttl.py` | `DEFAULT_TTL`, clock default, deadline calculation, expiry test |
| `cachekit/loader.py` | `SingleFlight`: one loader per key under concurrency |

`from cachekit import Cache, CacheStats, DEFAULT_TTL, system_clock`.

## Constructor

```python
Cache(capacity, ttl=None, sizefn=None, clock=None)
```

- `capacity` is the maximum total size of stored entries. It must be a
  positive number; otherwise `ValueError` is raised.
- `ttl` is the default time-to-live in seconds for entries stored without an
  explicit `ttl`. It is either a non-negative number or `None` (no expiry).
  A negative value raises `ValueError`.
- `sizefn` is `None` or a callable `sizefn(key, value)` returning the
  non-negative size of the entry. It is evaluated exactly once per `set` or
  successful load. When `sizefn` is `None`, every entry has size `1`.
- `clock` is `None` or a zero-argument callable returning the current time in
  seconds as a number. `None` selects the default monotonic clock
  (`system_clock`). All expiry decisions use this clock; with an injected
  fake clock the cache has no dependence on wall-clock time.

## Time, TTL and expiry

An entry stored at clock time `t0` with TTL `T` has deadline `t0 + T`.
An entry is **expired** at time `now` exactly when:

```
deadline is not None and now >= deadline
```

So an entry is already expired at its deadline, and `ttl=0` produces an entry
that is expired the instant it is stored. `ttl=None` gives a deadline of
`None`: the entry never expires.

`set(key, value, ttl=DEFAULT_TTL)`:

- `ttl is DEFAULT_TTL` uses the cache's default TTL (`None` included).
- `ttl=None` stores an entry without a deadline, regardless of the cache
  default.
- Any other value is that entry's TTL in seconds and must be non-negative;
  a negative value raises `ValueError` and leaves the cache unchanged.
- Storing replaces any existing entry for the key, including an expired one.
  Replacing an entry is neither an expiration nor an eviction.

`Cache.set` reads the clock once per call.

## Recency and ordering

Ordering is always from least recently used (first) to most recently used
(last).

- `set` makes the key most recently used, both for a new key and for an
  overwrite of an existing key.
- A successful `get` of a live entry makes the key most recently used.
- A `get` that misses or finds an expired entry does not change recency.
- `get_or_load` returning a cached live value makes the key most recently
  used; a value it loads is inserted the same way as `set`.
- `__contains__`, `__len__`, `size`, `keys`, `items`, `snapshot`,
  `purge_expired`, `delete` and `clear` do not change recency.

## Capacity and size accounting

The size of an entry is `sizefn(key, value)` or `1` when no `sizefn` is
configured. Total stored size is the sum of the sizes of **all entries
physically stored**, including expired entries that have not been reclaimed
yet.

After every `set` (including an overwrite), capacity is enforced as follows
when total stored size exceeds `capacity`:

1. Remove every expired stored entry, in least-recently-used-first order.
   Each removal increments `expirations`.
2. Then, while total stored size still exceeds `capacity`, remove the least
   recently used live entry. Each removal increments `evictions`.

Removing entries never changes the relative order of the survivors. An entry
whose own size exceeds `capacity` is therefore inserted and then reclaimed by
the same loop; it does not remain in the cache. Sizes are trusted to be
non-negative numbers and may be zero.

`len(cache)` is the number of physically stored entries (expired ones
included). `cache.size` is their total size (expired ones included).

## Statistics

`cache.stats` returns a `CacheStats` **copy** with four cumulative counters.
`reset_stats()` resets all four to zero. Counters are per `Cache` instance.

- `hits`: lookups that returned a live cached value.
- `misses`: lookups that did not return a live cached value. An expired
  lookup is a miss.
- `expirations`: entries discarded because they were expired, by any
  operation (`get`, `get_or_load`, `purge_expired`, or capacity reclamation).
  Each removed entry counts once.
- `evictions`: live entries discarded to enforce capacity. Expired removals
  are never evictions.

An expired lookup therefore increments `expirations` **and** `misses`, never
`hits`.

The following operations do not change any counter: `__contains__`, `keys`,
`items`, `snapshot`, `delete`, `clear`.

`Cache.get` reads the clock once per call. `get_or_load` reads it once for its
lookup, and one more time when storing a loaded value (because storing follows
the `set` rules).

## get_or_load and single-flight

```python
get_or_load(key, loader, ttl=DEFAULT_TTL)
```

- It first performs one cache lookup with the same hit/miss/expiration
  accounting as `get`. A live entry is returned and the loader is not called.
- Otherwise `loader(key)` is called. Its return value is stored with the
  given TTL (same rules as `set`, including capacity enforcement) and
  returned.
- **Single-flight:** while a loader for a key is running, every other caller
  that misses that same key waits for that loader instead of starting a
  second one, then receives its result. At most one loader per key runs at a
  time for a given `Cache`. Loaders for different keys are not serialized.
- **Errors:** if the loader raises, the exception propagates to the caller.
  No entry is stored for the key, no stale or placeholder value is left
  behind, and a later `get_or_load` for the key calls the loader again.
  Callers that were waiting on the same load raise the same exception
  instance. An exception is never cached and never returned as a value.

The cache otherwise provides no synchronization between independent
operations; only the per-key single-flight guarantee above is promised.

## Explicit expiry purge

`purge_expired()` removes every stored entry whose deadline is `now >=
deadline`, using one clock read, and returns the number removed. It increments
`expirations` once per removed entry and changes no other counter, no recency
of the survivors, and no values.

## Views: keys, items, snapshot

- `keys()` returns a list of live keys in least-recently-used-first order.
- `items()` returns a list of live `(key, value)` pairs in the same order.
- `snapshot()` returns a detached `dict` of the live entries; its iteration
  order is least-recently-used first. Mutating the returned dict does not
  affect the cache.

Expired entries are omitted from all three views. These methods are
read-only: they do not remove expired entries, do not change counters and do
not change recency. (An expired entry may still remain in physical storage
and be counted by `len`/`size` until a `get`, `purge_expired`, or capacity
reclamation removes it.)

## Other operations

- `get(key, default=None)` returns the live value or `default`. It removes an
  expired entry it encounters and records one expiration and one miss.
  A missing key records one miss.
- `__contains__(key)` returns whether a live entry exists for the key. It is
  read-only and records no counters.
- `delete(key)` removes a stored entry, live or expired, without recording a
  counter, and returns `True` when an entry was removed, `False` otherwise.
- `clear()` removes all stored entries without recording counters or resetting
  the counters.

## Compatibility

Python 3.8+, standard library only, no network access. The package must not
depend on locale, hash randomization, or the current date.
