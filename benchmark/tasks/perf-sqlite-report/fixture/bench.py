#!/usr/bin/env python3
"""Small deterministic benchmark for salesreport."""

import hashlib
import json
import os
import statistics
import tempfile
import time

from salesreport import build_db, report

ROWS = 32000
SEED = 11
START_DATE = "2024-02-01"
END_DATE = "2024-05-31"
RUNS = 3


def main():
    with tempfile.TemporaryDirectory() as directory:
        db_path = os.path.join(directory, "sales.db")
        build_db(db_path, ROWS, SEED)

        timings = []
        checksum = ""
        result = None
        for run in range(RUNS):
            started = time.perf_counter()
            result = report(db_path, START_DATE, END_DATE)
            elapsed = time.perf_counter() - started
            timings.append(elapsed)
            payload = json.dumps(result, sort_keys=True, separators=(",", ":"))
            checksum = hashlib.sha256(payload.encode("utf-8")).hexdigest()
            print("run %d: %.4fs" % (run + 1, elapsed))

    print("rows=%d orders=%d range=%s..%s" % (
        ROWS, result["order_count"], START_DATE, END_DATE
    ))
    print("median: %.4fs" % statistics.median(timings))
    print("checksum: %s" % checksum)


if __name__ == "__main__":
    main()
