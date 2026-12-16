"""Record validation and normalization."""

import datetime
import re

_TS_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")
_TS_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


def _minute_of(timestamp):
    if not isinstance(timestamp, str) or not _TS_RE.match(timestamp):
        return None
    try:
        moment = datetime.datetime.strptime(timestamp, _TS_FORMAT)
    except ValueError:
        return None
    return moment.isoformat()[:16]


def normalize(raw):
    """Return a normalized dict for a valid record, or None."""
    if not isinstance(raw, dict):
        return None

    minute = _minute_of(raw.get("ts"))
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

    return {
        "minute": minute,
        "service": service,
        "status_class": "%dxx" % (status // 100),
        "latency_ms": latency,
        "endpoint": endpoint,
        "error": status >= 500,
    }
