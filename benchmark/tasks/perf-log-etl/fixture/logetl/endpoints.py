"""Top endpoints by request count."""

from . import reader, schema


def top_endpoints(path, limit=5):
    """Return the busiest endpoints as ``[{"endpoint": ..., "count": ...}]``."""
    names = []
    for raw in reader.parse_records(path):
        record = schema.normalize(raw)
        if record is None:
            continue
        names.append(record["endpoint"])

    counts = {}
    for name in names:
        if name not in counts:
            counts[name] = names.count(name)

    ordered = sorted(counts.items(), key=lambda item: (-item[1], item[0]))
    return [
        {"endpoint": name, "count": count} for name, count in ordered[:limit]
    ]
