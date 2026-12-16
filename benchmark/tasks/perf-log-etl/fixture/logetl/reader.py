"""Reading and JSON parsing for JSONL files."""

import json


def read_lines(path):
    """Return every line of the file."""
    with open(path, "r", encoding="utf-8") as handle:
        return handle.readlines()


def parse_records(path):
    """Return every non-blank line parsed as JSON."""
    records = []
    for line in read_lines(path):
        line = line.strip()
        if not line:
            continue
        try:
            record = json.loads(line)
        except ValueError:
            continue
        records.append(record)
    return records
