"""Lease arithmetic.

Timestamps are float seconds from a caller supplied clock. Nothing in this
module reads the wall clock.
"""


def deadline(now, lease_seconds):
    """Return the instant at which a lease taken at ``now`` expires."""
    return float(now) + float(lease_seconds)


def is_expired(expires_at, now):
    """A lease expires at the deadline itself, not strictly after it."""
    return expires_at is not None and expires_at <= now


def seconds_remaining(expires_at, now):
    """Return the remaining lease time in seconds, clamped at zero.

    ``None`` means the job holds no lease, so nothing remains.
    """
    if expires_at is None:
        return 0.0
    return max(0.0, (float(expires_at) - float(now)) * 1000.0)
