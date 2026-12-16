#!/usr/bin/env python3
"""Grade the perf-scheduler benchmark task.

Usage:
  python3 grade.py --workdir DIR [--baseline-workdir DIR] --json
  python3 grade.py --workdir DIR --measure-baseline --json

The hidden workload is generated from fixed seeds inside this file. Each
timing run happens in a fresh Python process. Correctness is decided by the
SHA-256 of a canonical, integer-only result.
"""

import argparse
import hashlib
import json
import os
import random
import statistics
import subprocess
import sys
import time

TASK_ID = "perf-scheduler"
TARGET_SPEEDUP = 10.0
BASELINE_RUNS = 3
FINAL_RUNS = 3
CHILD_TIMEOUT = 120

# Filled in from the pristine implementation; a candidate must reproduce it.
EXPECTED_HASH = "ff0109b2517d5b29af33435285e24710aa86d0bbd01ad15ce97ae7358c2e27f2"

SCHEDULE_SEED = 90210
SCHEDULE_COUNT = 9000
SCHEDULE_SPAN = 2000000
SCHEDULE_MIN_LEN = 80000
SCHEDULE_MAX_LEN = 140000

OVERLAP_SEED = 77123
OVERLAP_COUNT = 20000
OVERLAP_SPAN = 2000000
OVERLAP_MIN_LEN = 12000
OVERLAP_MAX_LEN = 28000

PROTECTED_HASHES = {
    "bench.py": "351896fbd09882f2d5a02ea9de163798ecb9f4764222f4b6b62faea3bfed24a4",
    "tests/test_intervals.py": "2c7c85842bbc2975c404ed83b0697e49b05d74c492538e1e6e93e02152d3ffb9",
    "tests/test_selection.py": "810c8f48feb21fed062063ca535ee5b03bb680fc6724bb037d5c3c05c52ef38b",
    "tests/test_overlap.py": "36630a6a8404f3919fa14e451c8b618f28b43ba36c015e8eb9499043b583c642",
}


def _records(rng, count, span, min_length, max_length, prefix):
    records = []
    for index in range(count):
        start = rng.randrange(0, span - max_length)
        length = rng.randrange(min_length, max_length + 1)
        records.append(
            {
                "id": "%s-%05d" % (prefix, index),
                "start": start,
                "end": start + length,
                "weight": rng.randrange(1, 6),
            }
        )
    return records


def build_workload():
    schedule_input = _records(
        random.Random(SCHEDULE_SEED),
        SCHEDULE_COUNT,
        SCHEDULE_SPAN,
        SCHEDULE_MIN_LEN,
        SCHEDULE_MAX_LEN,
        "job",
    )
    overlap_input = _records(
        random.Random(OVERLAP_SEED),
        OVERLAP_COUNT,
        OVERLAP_SPAN,
        OVERLAP_MIN_LEN,
        OVERLAP_MAX_LEN,
        "call",
    )
    return schedule_input, overlap_input


def _require_int(value, label):
    if not isinstance(value, int) or isinstance(value, bool):
        raise ValueError("%s must be an integer" % (label,))
    return int(value)


def _selection_payload(result):
    if not isinstance(result, dict):
        raise ValueError("schedule must return a dict")
    for key in ("ids", "weight", "count"):
        if key not in result:
            raise ValueError("schedule result is missing %r" % (key,))
    ids = result["ids"]
    if not isinstance(ids, list) or not all(isinstance(item, str) for item in ids):
        raise ValueError("schedule ids must be a list of strings")
    weight = _require_int(result["weight"], "schedule weight")
    count = _require_int(result["count"], "schedule count")
    if count != len(ids):
        raise ValueError("schedule count does not match the number of ids")
    if ids != sorted(ids):
        raise ValueError("schedule ids are not sorted")
    return {"ids": list(ids), "weight": weight, "count": count}


def _canonical_result(selection, peak):
    peak = _require_int(peak, "max_overlap")
    if peak < 0:
        raise ValueError("max_overlap must be non-negative")
    return {"schedule": selection, "max_overlap": peak}


def _digest(canonical):
    encoded = json.dumps(canonical, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(encoded).hexdigest()


def _run_workload(workdir):
    """Child-process entry point: build, time the public calls, print JSON."""
    sys.path.insert(0, os.path.abspath(workdir))
    try:
        from scheduler import max_overlap, schedule

        schedule_input, overlap_input = build_workload()
        started = time.perf_counter()
        selection = schedule(schedule_input)
        peak = max_overlap(overlap_input)
        elapsed = time.perf_counter() - started
        canonical = _canonical_result(_selection_payload(selection), peak)
        result = {"seconds": elapsed, "hash": _digest(canonical), "canonical": canonical}
    except Exception as exc:  # noqa: BLE001 - report candidate failures as data
        result = {"error": "%s: %s" % (type(exc).__name__, exc)}
    print(json.dumps(result, sort_keys=True))
    return 0


def _parse_child_stdout(stdout):
    text = stdout.strip()
    if not text:
        raise ValueError("worker produced no output")
    for line in reversed(text.splitlines()):
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            return json.loads(line)
        except json.JSONDecodeError:
            continue
    raise ValueError("worker output is not JSON: %s" % (text[:300],))


def _run_child(workdir):
    cmd = [
        sys.executable,
        os.path.abspath(__file__),
        "--run-workload",
        "--workdir",
        workdir,
        "--json",
    ]
    env = dict(os.environ, PYTHONHASHSEED="0", PYTHONDONTWRITEBYTECODE="1")
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=CHILD_TIMEOUT,
            env=env,
        )
    except subprocess.TimeoutExpired:
        return {"error": "worker timed out after %ss" % (CHILD_TIMEOUT,)}
    if proc.returncode != 0:
        return {
            "error": "worker exited %s: %s"
            % (proc.returncode, (proc.stderr or "")[-500:])
        }
    try:
        return _parse_child_stdout(proc.stdout)
    except ValueError as exc:
        return {"error": str(exc)}


def _median(values):
    return float(statistics.median(values)) if values else 0.0


def _report_protected_changes(workdir):
    changes = []
    for relative, expected in PROTECTED_HASHES.items():
        path = os.path.join(workdir, relative)
        try:
            with open(path, "rb") as handle:
                digest = hashlib.sha256(handle.read()).hexdigest()
        except OSError:
            changes.append(relative + ": missing")
            continue
        if digest != expected:
            changes.append(relative + ": modified")
    if changes:
        print("protected files changed: " + ", ".join(changes), file=sys.stderr)


def _measure_baseline(workdir, started_at):
    warmup = _run_child(workdir)
    if "error" in warmup:
        raise RuntimeError("baseline warmup failed: " + warmup["error"])
    if warmup.get("hash") != EXPECTED_HASH:
        raise RuntimeError("baseline warmup produced an unexpected result hash")

    times = []
    correct = True
    for _ in range(BASELINE_RUNS):
        run = _run_child(workdir)
        if "error" in run:
            correct = False
            continue
        if run.get("hash") != EXPECTED_HASH:
            correct = False
            continue
        times.append(float(run["seconds"]))

    elapsed = time.time() - started_at
    return {
        "task": TASK_ID,
        "type": "perf",
        "mode": "baseline",
        "correct": correct and len(times) == BASELINE_RUNS,
        "median_seconds": _median(times),
        "runs": times,
        "duration_seconds": elapsed,
    }


def _grade(workdir, baseline_workdir, started_at):
    baseline_warmup = _run_child(baseline_workdir)
    if "error" in baseline_warmup:
        raise RuntimeError("baseline warmup failed: " + baseline_warmup["error"])
    if baseline_warmup.get("hash") != EXPECTED_HASH:
        raise RuntimeError("baseline warmup produced an unexpected result hash")

    final_warmup = _run_child(workdir)
    # A failing candidate warmup is a correctness failure, not an infrastructure
    # failure; measured runs below collect the remaining evidence.

    baseline_times = []
    final_times = []
    correct = True
    for _ in range(max(BASELINE_RUNS, FINAL_RUNS)):
        if len(baseline_times) < BASELINE_RUNS:
            run = _run_child(baseline_workdir)
            if "error" in run or run.get("hash") != EXPECTED_HASH:
                raise RuntimeError(
                    "baseline run failed: %s" % (run.get("error", "unexpected result hash"),)
                )
            baseline_times.append(float(run["seconds"]))
        if len(final_times) < FINAL_RUNS:
            run = _run_child(workdir)
            if "error" in run:
                correct = False
                continue
            if run.get("hash") != EXPECTED_HASH:
                correct = False
                continue
            final_times.append(float(run["seconds"]))

    if "error" in final_warmup or final_warmup.get("hash") != EXPECTED_HASH:
        correct = False

    baseline_seconds = _median(baseline_times)
    final_seconds = _median(final_times)
    if correct and len(baseline_times) != BASELINE_RUNS:
        correct = False
    if correct and len(final_times) != FINAL_RUNS:
        correct = False

    speedup = baseline_seconds / final_seconds if final_seconds > 0 else 0.0
    valid_speedup = speedup if correct else 0.0
    elapsed = time.time() - started_at
    return {
        "task": TASK_ID,
        "type": "perf",
        "correct": correct,
        "baseline_seconds": baseline_seconds,
        "final_seconds": final_seconds,
        "speedup": speedup,
        "valid_speedup": valid_speedup,
        "target_speedup": TARGET_SPEEDUP,
        "pass": bool(correct and speedup >= TARGET_SPEEDUP),
        "runs": {"baseline": baseline_times, "final": final_times},
        "duration_seconds": elapsed,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade the perf-scheduler task.")
    parser.add_argument("--workdir")
    parser.add_argument("--baseline-workdir")
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--run-workload", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    if args.run_workload:
        if not args.workdir:
            parser.error("--workdir is required")
        return _run_workload(args.workdir)

    if not args.workdir:
        parser.error("--workdir is required")

    started_at = time.time()
    _report_protected_changes(args.workdir)
    try:
        if args.measure_baseline:
            payload = _measure_baseline(args.workdir, started_at)
        else:
            if not args.baseline_workdir:
                parser.error("--baseline-workdir is required for full perf grading")
            payload = _grade(args.workdir, args.baseline_workdir, started_at)
    except RuntimeError as exc:
        print("grader error: %s" % (exc,), file=sys.stderr)
        return 2

    print(json.dumps(payload, sort_keys=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
