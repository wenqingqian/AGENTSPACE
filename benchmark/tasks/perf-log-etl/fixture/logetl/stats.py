"""Whole-file totals."""

from . import reader, schema


def summarize(path):
    """Return ``(total, error_count)`` over valid records."""
    total = 0
    errors = 0
    for raw in reader.parse_records(path):
        record = schema.normalize(raw)
        if record is None:
            continue
        total += 1
        if record["error"]:
            errors += 1
    return total, errors
