"""Record validation and normalization."""

import re

_DAYS_IN_MONTH = (31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
_STATUS_CLASSES = ("", "1xx", "2xx", "3xx", "4xx", "5xx")
_TS_RE = re.compile(
    r"([0-9]{4})-([0-9]{2})-([0-9]{2})T"
    r"([0-9]{2}):([0-9]{2}):([0-9]{2})Z"
)
_CACHE_MISS = object()


def _is_leap_year(year):
    return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)


def _minute_of(timestamp, cache):
    """Return the minute key for a valid timestamp, or None."""
    if not isinstance(timestamp, str):
        return None
    if cache is not None:
        cached = cache.get(timestamp, _CACHE_MISS)
        if cached is not _CACHE_MISS:
            return cached

    minute = None
    match = _TS_RE.fullmatch(timestamp)
    if match is not None:
        year = int(match.group(1))
        month = int(match.group(2))
        day = int(match.group(3))
        hour = int(match.group(4))
        minute_of_hour = int(match.group(5))
        second = int(match.group(6))
        if year >= 1 and 1 <= month <= 12:
            days = _DAYS_IN_MONTH[month - 1]
            if month == 2 and _is_leap_year(year):
                days = 29
            if (
                1 <= day <= days
                and hour <= 23
                and minute_of_hour <= 59
                and second <= 59
            ):
                minute = timestamp[:16]

    if cache is not None:
        cache[timestamp] = minute
    return minute


def normalize(raw, minute_cache=None):
    """Return a normalized tuple for a valid record, or None.

    Tuple layout: (minute, service, status_class, latency_ms, endpoint, error).
    """
    if not isinstance(raw, dict):
        return None

    minute = _minute_of(raw.get("ts"), minute_cache)
    if minute is None:
        return None

    service = raw.get("service")
    if not isinstance(service, str) or not service:
        return None

    status = raw.get("status")
    if isinstance(status, bool) or not isinstance(status, int):
        return None
    if status < 100 or status > 599:
        return None

    latency = raw.get("latency_ms")
    if isinstance(latency, bool) or not isinstance(latency, int):
        return None
    if latency < 0:
        return None

    endpoint = raw.get("endpoint")
    if not isinstance(endpoint, str) or not endpoint:
        return None

    return (
        minute,
        service,
        _STATUS_CLASSES[status // 100],
        latency,
        endpoint,
        status >= 500,
    )
