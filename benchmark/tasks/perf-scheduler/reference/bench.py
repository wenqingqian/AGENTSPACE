#!/usr/bin/env python3
"""Visible benchmark for the scheduler package.

The workload is deliberately smaller than the one used for grading. It prints
the median runtime of three runs and a checksum of the canonical result so a
behavioral change is visible even when the timing looks fine.
"""

import hashlib
import json
import random
import statistics
import time

from scheduler import max_overlap, schedule

SEED = 20240517
SCHEDULE_COUNT = 4000
OVERLAP_COUNT = 12000
SPAN = 600000


def _records(rng, count, min_length, max_length, prefix):
    records = []
    for index in range(count):
        start = rng.randrange(0, SPAN - max_length)
        length = rng.randrange(min_length, max_length + 1)
        records.append(
            {
                "id": "%s-%05d" % (prefix, index),
                "start": start,
                "end": start + length,
                "weight": rng.randrange(1, 7),
            }
        )
    return records


def build_workload():
    rng = random.Random(SEED)
    schedule_input = _records(rng, SCHEDULE_COUNT, 20000, 60000, "job")
    overlap_input = _records(rng, OVERLAP_COUNT, 6000, 18000, "call")
    return schedule_input, overlap_input


def run_once(schedule_input, overlap_input):
    started = time.perf_counter()
    selection = schedule(schedule_input)
    peak = max_overlap(overlap_input)
    elapsed = time.perf_counter() - started
    canonical = {
        "schedule": {
            "ids": selection["ids"],
            "weight": selection["weight"],
            "count": selection["count"],
        },
        "max_overlap": peak,
    }
    encoded = json.dumps(canonical, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return elapsed, hashlib.sha256(encoded).hexdigest()


def main():
    schedule_input, overlap_input = build_workload()
    times = []
    checksum = ""
    for _ in range(3):
        elapsed, checksum = run_once(schedule_input, overlap_input)
        times.append(elapsed)
    print("runs: %s" % " ".join("%.4fs" % value for value in times))
    print("median: %.4fs" % statistics.median(times))
    print("checksum: %s" % checksum)


if __name__ == "__main__":
    main()
