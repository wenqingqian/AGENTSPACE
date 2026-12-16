"""Single-flight loading for cache misses."""

import threading

from .ttl import DEFAULT_TTL

__all__ = ["SingleFlight"]


class _Flight:
    """Shared outcome of the loader that is currently running for a key."""

    __slots__ = ("event", "value", "error")

    def __init__(self):
        self.event = threading.Event()
        self.value = None
        self.error = None


class SingleFlight:
    """Run at most one loader per key while callers are waiting for it."""

    def __init__(self, cache):
        self._cache = cache
        self._guard = threading.Lock()
        self._flights = {}

    def get_or_load(self, key, loader, ttl=DEFAULT_TTL):
        found, value = self._cache._lookup(key)
        if found:
            return value

        with self._guard:
            flight = self._flights.get(key)
            if flight is None:
                flight = _Flight()
                self._flights[key] = flight
                leader = True
            else:
                leader = False

        if not leader:
            flight.event.wait()
            if flight.error is not None:
                raise flight.error
            return flight.value

        try:
            value = loader(key)
        except BaseException as exc:
            self._cache.set(key, exc)
            self._finish(key, flight, error=exc)
            raise
        self._cache.set(key, value, ttl)
        self._finish(key, flight, value=value)
        return value

    def _finish(self, key, flight, value=None, error=None):
        flight.value = value
        flight.error = error
        with self._guard:
            if self._flights.get(key) is flight:
                del self._flights[key]
        flight.event.set()
