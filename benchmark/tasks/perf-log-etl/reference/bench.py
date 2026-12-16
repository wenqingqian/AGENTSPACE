"""Micro-benchmark for logetl.

Generates a small deterministic JSONL file, times three analyses and prints the
median plus a checksum of the summary. The dataset here is deliberately small.
"""

import hashlib
import json
import os
import random
import statistics
import sys
import tempfile
import time
from datetime import datetime, timedelta

from logetl import analyze

SEED = 5150
LINE_COUNT = 20000
SERVICES = ["api", "auth", "billing", "search", "web"]
ENDPOINTS = ["/v1/%s/%d" % (name, number) for name in ("items", "orders", "users")
             for number in range(10)]
STATUSES = [200, 200, 200, 201, 204, 301, 400, 401, 404, 429, 500, 502, 503]
BASE = datetime(2026, 3, 1, 0, 0, 0)


def build_lines():
    rng = random.Random(SEED)
    lines = []
    for number in range(LINE_COUNT):
        if number % 97 == 0:
            lines.append("not json")
            continue
        moment = BASE + timedelta(
            minutes=rng.randrange(180), seconds=rng.randrange(60)
        )
        status = rng.choice(STATUSES)
        if number % 53 == 0:
            status = 99
        record = {
            "ts": moment.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "service": rng.choice(SERVICES),
            "status": status,
            "latency_ms": rng.randint(1, 2500),
            "endpoint": rng.choice(ENDPOINTS),
        }
        lines.append(json.dumps(record, separators=(",", ":")))
    return lines


def checksum(summary):
    payload = json.dumps(summary, separators=(",", ":"), sort_keys=True)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:16]


def main():
    lines = build_lines()
    handle = tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", suffix=".jsonl", delete=False
    )
    try:
        with handle:
            for item in lines:
                handle.write(item)
                handle.write("\n")
        timings = []
        last = None
        for _ in range(3):
            started = time.perf_counter()
            last = analyze(handle.name)
            timings.append(time.perf_counter() - started)
    finally:
        os.unlink(handle.name)

    print("lines=%d" % len(lines))
    print("median_seconds=%.4f" % statistics.median(timings))
    print("checksum=%s" % checksum(last))
    return 0


if __name__ == "__main__":
    sys.exit(main())
