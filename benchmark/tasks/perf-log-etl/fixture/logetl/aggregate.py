"""Grouping by minute, service and status class."""

from . import reader, schema


def collect(path):
    """Return ``{(minute, service, status_class): [latency_ms, ...]}``."""
    groups = {}
    for raw in reader.parse_records(path):
        record = schema.normalize(raw)
        if record is None:
            continue
        key = (record["minute"], record["service"], record["status_class"])
        bucket = groups.get(key)
        if bucket is None:
            groups[key] = [record["latency_ms"]]
        else:
            bucket.append(record["latency_ms"])
    return groups
