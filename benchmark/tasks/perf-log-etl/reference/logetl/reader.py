"""Streaming reader for JSONL files."""

import json


def iter_json_lines(path):
    """Yield every non-blank line parsed as JSON."""
    with open(path, "r", encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line:
                continue
            try:
                yield json.loads(line)
            except ValueError:
                continue
