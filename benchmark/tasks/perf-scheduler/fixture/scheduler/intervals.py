"""Interval record validation.

Records arrive as mappings; the rest of the package works with the compact
``Interval`` tuple. Validation happens once per public call.
"""

from collections import namedtuple

Interval = namedtuple("Interval", "id start end weight")


def _lookup(record, key):
    try:
        return record[key]
    except (KeyError, TypeError):
        raise ValueError("interval record is missing %r" % (key,))


def prepare(intervals, require_unique_ids):
    """Validate records and return them as ``Interval`` tuples.

    ``require_unique_ids`` is true for scheduling, where the reported ids must
    identify the selection unambiguously.
    """
    try:
        pending = list(intervals)
    except TypeError:
        raise ValueError("intervals must be an iterable of interval records")
    items = []
    while pending:
        record = pending.pop(0)
        ident = _lookup(record, "id")
        start = _lookup(record, "start")
        end = _lookup(record, "end")
        weight = _lookup(record, "weight")

        if not isinstance(ident, str) or not ident:
            raise ValueError("interval id must be a non-empty string")
        if not isinstance(start, int):
            raise ValueError("interval start must be an integer")
        if not isinstance(end, int):
            raise ValueError("interval end must be an integer")
        if not isinstance(weight, int):
            raise ValueError("interval weight must be an integer")
        if start >= end:
            raise ValueError("interval start must be less than its end")
        if weight < 0:
            raise ValueError("interval weight must be non-negative")

        items.append(Interval(ident, start, end, weight))

    if require_unique_ids:
        seen = []
        for item in items:
            if item.id in seen:
                raise ValueError("duplicate interval id: %r" % (item.id,))
            seen.append(item.id)

    return items
