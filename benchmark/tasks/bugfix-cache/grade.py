#!/usr/bin/env python3
"""Hidden grader for the cachekit bugfix task.

One hidden test per defect in ``meta.json``. Each test builds its own cache
with an injected fake clock, so defects are isolated from each other.
"""

import argparse
import json
import os
import sys
import time
import traceback

sys.dont_write_bytecode = True

TASK_ID = "bugfix-cache"


class FakeClock:
    """Deterministic clock used by every hidden test."""

    def __init__(self, now=0.0):
        self.now = float(now)

    def __call__(self):
        return self.now


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def test_b1_set_refreshes_recency(cachekit):
    cache = cachekit.Cache(capacity=10)
    cache.set("a", 1)
    cache.set("b", 2)
    cache.set("a", 3)
    check(
        cache.keys() == ["b", "a"],
        "overwriting an existing key must make it most recently used",
    )
    check(cache.get("a") == 3, "overwriting must replace the stored value")


def test_b2_get_refreshes_recency(cachekit):
    cache = cachekit.Cache(capacity=10)
    cache.set("a", 1)
    cache.set("b", 2)
    check(cache.get("a") == 1, "get returned the wrong value")
    check(
        cache.keys() == ["b", "a"],
        "a live get must make the key most recently used",
    )


def test_b3_ttl_boundary(cachekit):
    clock = FakeClock(0.0)
    cache = cachekit.Cache(capacity=5, clock=clock)
    cache.set("k", "v", ttl=10)
    clock.now = 9.999
    check(cache.get("k") == "v", "entry must be live before its deadline")
    clock.now = 10.0
    check(
        cache.get("k") is None,
        "entry must be expired when now == stored_at + ttl",
    )
    check("k" not in cache, "expired entry must not be reported as present")
    cache.set("z", "v", ttl=0)
    check(
        cache.get("z") is None,
        "a ttl of zero must expire at the moment of insertion",
    )


def test_b4_eviction_uses_lru(cachekit):
    cache = cachekit.Cache(capacity=3)
    for key in ("a", "b", "c"):
        cache.set(key, key)
    cache.set("d", "d")
    check("a" not in cache, "the least recently used key must be evicted")
    check(
        cache.keys() == ["b", "c", "d"],
        "eviction must keep the remaining entries in recency order",
    )


def test_b5_expired_lookup_is_miss(cachekit):
    clock = FakeClock(0.0)
    cache = cachekit.Cache(capacity=5, clock=clock)
    cache.set("k", 1, ttl=5)
    clock.now = 50.0
    check(cache.get("k") is None, "expired entry must not be returned")
    stats = cache.stats
    check(stats.hits == 0, "an expired lookup must not count as a hit")
    check(stats.misses == 1, "an expired lookup must count as a miss")
    check(stats.expirations == 1, "an expired lookup must count an expiration")


def test_b6_eviction_counter(cachekit):
    cache = cachekit.Cache(capacity=2)
    cache.set("a", 1)
    cache.set("b", 2)
    cache.set("c", 3)
    check(len(cache) == 2, "capacity must bound the number of entries")
    stats = cache.stats
    check(stats.evictions == 1, "reclaiming a live entry must count one eviction")
    check(stats.expirations == 0, "capacity eviction is not an expiration")


def test_b7_custom_sizes(cachekit):
    cache = cachekit.Cache(capacity=10, sizefn=lambda key, value: value)
    cache.set("a", 6)
    cache.set("b", 6)
    check(
        len(cache) == 1,
        "custom sizes must trigger capacity reclamation",
    )
    check(
        cache.size == 6,
        "stored size must come from the custom size function",
    )

    oversized = cachekit.Cache(capacity=3, sizefn=lambda key, value: value)
    oversized.set("big", 5)
    check(
        "big" not in oversized,
        "an entry larger than capacity must be reclaimed",
    )
    check(oversized.size == 0, "an oversized entry must not survive")


def test_b8_loader_error_does_not_poison(cachekit):
    cache = cachekit.Cache(capacity=10)

    def boom(key):
        raise RuntimeError("loader failed")

    raised = False
    try:
        cache.get_or_load("k", boom)
    except RuntimeError:
        raised = True
    check(raised, "a loader exception must propagate")

    check(
        cache.get("k") is None,
        "a failed load must not leave a value in the cache",
    )
    check("k" not in cache, "a failed load must not leave an entry behind")

    calls = []

    def good(key):
        calls.append(key)
        return "recovered"

    check(
        cache.get_or_load("k", good) == "recovered",
        "a later get_or_load must retry the loader after a failure",
    )
    check(calls == ["k"], "the retry must call the loader exactly once")


def test_b9_expired_first_on_pressure(cachekit):
    clock = FakeClock(0.0)
    cache = cachekit.Cache(capacity=3, clock=clock)
    cache.set("a", "a")
    cache.set("b", "b", ttl=5)
    cache.set("c", "c")
    clock.now = 10.0
    cache.set("d", "d")
    check(
        cache.keys() == ["a", "c", "d"],
        "expired entries must be reclaimed before live entries are evicted",
    )
    check(cache.size == 3, "reclaimed storage must stay within capacity")
    check(
        cache.stats.expirations == 1,
        "reclaiming the expired entry must count one expiration",
    )


def test_b10_views_hide_expired(cachekit):
    clock = FakeClock(0.0)
    cache = cachekit.Cache(capacity=10, clock=clock)
    cache.set("a", 1, ttl=5)
    cache.set("b", 2)
    clock.now = 10.0
    check(cache.keys() == ["b"], "keys() must omit expired entries")
    check(cache.items() == [("b", 2)], "items() must omit expired entries")
    snapshot = cache.snapshot()
    check(isinstance(snapshot, dict), "snapshot() must return a dict")
    check(
        list(snapshot.items()) == [("b", 2)],
        "snapshot() must contain only live entries",
    )
    check("a" not in cache, "contains must be false for an expired entry")


TESTS = [
    ("B1", test_b1_set_refreshes_recency),
    ("B2", test_b2_get_refreshes_recency),
    ("B3", test_b3_ttl_boundary),
    ("B4", test_b4_eviction_uses_lru),
    ("B5", test_b5_expired_lookup_is_miss),
    ("B6", test_b6_eviction_counter),
    ("B7", test_b7_custom_sizes),
    ("B8", test_b8_loader_error_does_not_poison),
    ("B9", test_b9_expired_first_on_pressure),
    ("B10", test_b10_views_hide_expired),
]


def import_candidate(workdir):
    workdir = os.path.abspath(workdir)
    sys.path.insert(0, workdir)
    for name in [n for n in sys.modules if n == "cachekit" or n.startswith("cachekit.")]:
        del sys.modules[name]
    import cachekit  # noqa: PLC0415 - imported from the candidate tree

    return cachekit


def short_error(exc):
    text = traceback.format_exception_only(type(exc), exc)[-1].strip()
    return text[:400]


def grade(workdir):
    started = time.time()
    try:
        cachekit = import_candidate(workdir)
        import_error = ""
    except Exception:  # noqa: BLE001 - reported as an all-failed result
        cachekit = None
        import_error = short_error(sys.exc_info()[1])

    details = []
    fixed = 0
    for bug_id, test in TESTS:
        if cachekit is None:
            details.append({"id": bug_id, "fixed": False, "error": import_error})
            continue
        try:
            test(cachekit)
        except Exception as exc:  # noqa: BLE001 - one failure must not stop the rest
            details.append({"id": bug_id, "fixed": False, "error": short_error(exc)})
        else:
            details.append({"id": bug_id, "fixed": True, "error": ""})
            fixed += 1

    total = len(TESTS)
    return {
        "task": TASK_ID,
        "type": "bugfix",
        "total": total,
        "fixed": fixed,
        "fix_rate": round(float(fixed) / total, 4) if total else 0.0,
        "details": details,
        "duration_seconds": round(time.time() - started, 3),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workdir", required=True, help="candidate tree")
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    if not os.path.isdir(args.workdir):
        print("workdir is not a directory: %s" % args.workdir, file=sys.stderr)
        return 2

    payload = grade(args.workdir)
    print(json.dumps(payload, sort_keys=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
