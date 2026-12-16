"""get_or_load behavior, including single-flight under threads."""

import threading
import unittest

from cachekit import Cache


class LoaderTests(unittest.TestCase):
    def test_loader_runs_once_for_repeated_calls(self):
        cache = Cache(capacity=10)
        calls = []

        def load(key):
            calls.append(key)
            return "value"

        self.assertEqual(cache.get_or_load("k", load), "value")
        self.assertEqual(cache.get_or_load("k", load), "value")
        self.assertEqual(calls, ["k"])

    def test_loader_receives_the_key(self):
        cache = Cache(capacity=10)
        self.assertEqual(cache.get_or_load("alpha", lambda key: key * 2), "alphaalpha")

    def test_loader_errors_propagate(self):
        cache = Cache(capacity=10)

        def boom(key):
            raise ValueError("nope")

        with self.assertRaises(ValueError):
            cache.get_or_load("k", boom)

    def test_concurrent_misses_call_loader_once(self):
        cache = Cache(capacity=10)
        workers = 8
        barrier = threading.Barrier(workers)
        loader_started = threading.Event()
        release_loader = threading.Event()
        calls = []
        calls_lock = threading.Lock()
        results = []
        errors = []

        def load(key):
            with calls_lock:
                calls.append(key)
            loader_started.set()
            release_loader.wait(5)
            return "shared"

        def worker():
            try:
                barrier.wait(5)
                results.append(cache.get_or_load("shared", load))
            except BaseException as exc:  # noqa: BLE001 - surfaced in the test
                errors.append(exc)

        threads = [threading.Thread(target=worker) for _ in range(workers)]
        for thread in threads:
            thread.start()
        self.assertTrue(loader_started.wait(5))
        release_loader.set()
        for thread in threads:
            thread.join(5)

        self.assertEqual(errors, [])
        self.assertEqual(calls, ["shared"])
        self.assertEqual(results, ["shared"] * workers)


if __name__ == "__main__":
    unittest.main()
