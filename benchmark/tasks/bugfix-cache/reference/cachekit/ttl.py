"""Time helpers and expiry decisions."""

import time

__all__ = ["DEFAULT_TTL", "deadline_for", "is_expired", "system_clock"]


class _DefaultTTL:
    """Sentinel meaning "use the cache's default TTL"."""

    __slots__ = ()

    def __repr__(self):
        return "DEFAULT_TTL"


DEFAULT_TTL = _DefaultTTL()


def system_clock():
    """Return the default monotonic clock in seconds."""
    return time.monotonic()


def is_expired(now, deadline):
    """Return whether an entry with ``deadline`` is expired at ``now``.

    ``None`` means the entry never expires. A finite entry expires when the
    clock reaches its deadline, that is when ``now >= deadline``.
    """
    if deadline is None:
        return False
    return now >= deadline


def deadline_for(stored_at, ttl):
    """Return the absolute deadline for ``ttl`` seconds stored at ``stored_at``."""
    if ttl is None:
        return None
    return stored_at + ttl
