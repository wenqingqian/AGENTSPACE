#!/usr/bin/env python3
"""Hidden grader for perf-sqlite-report.

Usage:
  python3 grade.py --workdir DIR [--baseline-workdir DIR] --json
  python3 grade.py --workdir DIR --measure-baseline --json
"""

import argparse
import hashlib
import json
import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
META_PATH = os.path.join(HERE, "meta.json")
FIXTURE = os.path.join(HERE, "fixture")

ROWS = 100000
SEED = 90210
START_DATE = "2024-02-01"
END_DATE = "2024-05-15"
CHILD_TIMEOUT = 60
BUILD_TIMEOUT = 180

RUNNER = r'''
import hashlib
import json
import sys
import time
import traceback

workdir, db_path, start_date, end_date = sys.argv[1:5]
sys.path.insert(0, workdir)


def emit(payload):
    print("RESULT " + json.dumps(payload, sort_keys=True))


def contains_float(value):
    if isinstance(value, float):
        return True
    if isinstance(value, dict):
        return any(contains_float(item) for item in value.values())
    if isinstance(value, list):
        return any(contains_float(item) for item in value)
    return False


try:
    from salesreport import report

    started = time.perf_counter()
    result = report(db_path, start_date, end_date)
    elapsed = time.perf_counter() - started
    canonical = json.dumps(result, sort_keys=True, separators=(",", ":"))
    emit(
        {
            "ok": True,
            "seconds": elapsed,
            "sha256": hashlib.sha256(canonical.encode("utf-8")).hexdigest(),
            "type_ok": isinstance(result, dict),
            "has_float": contains_float(result),
        }
    )
except Exception:
    emit({"ok": False, "error": traceback.format_exc()[-3000:]})
'''

BUILD = r'''
import sys

sys.path.insert(0, sys.argv[1])
from salesreport import build_db

build_db(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
'''


def load_meta():
    with open(META_PATH, "r", encoding="utf-8") as handle:
        return json.load(handle)


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def protected_modifications(workdir, protected):
    changed = []
    for relative in protected:
        candidate = os.path.join(workdir, relative)
        pristine = os.path.join(FIXTURE, relative)
        if not os.path.isfile(candidate):
            changed.append(relative)
        elif not os.path.isfile(pristine) or sha256_file(candidate) != sha256_file(
            pristine
        ):
            changed.append(relative)
    return changed


def build_database(workdir, db_path):
    """Create the hidden database with the workspace's documented builder."""
    command = [
        sys.executable,
        "-B",
        "-I", "-B",
        "-c",
        BUILD,
        os.path.abspath(workdir),
        db_path,
        str(ROWS),
        str(SEED),
    ]
    try:
        proc = subprocess.run(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=BUILD_TIMEOUT,
            env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"),
        )
    except subprocess.TimeoutExpired:
        return "database build timed out after %ss" % BUILD_TIMEOUT
    if proc.returncode != 0:
        tail = (proc.stderr or "").strip().splitlines()[-3:]
        return "database build exited %s: %s" % (proc.returncode, " | ".join(tail))
    if not os.path.isfile(db_path):
        return "database build produced no file"
    return None


def run_child(workdir, db_path):
    command = [
        sys.executable,
        "-B",
        "-I", "-B",
        "-c",
        RUNNER,
        os.path.abspath(workdir),
        db_path,
        START_DATE,
        END_DATE,
    ]
    try:
        proc = subprocess.run(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=CHILD_TIMEOUT,
            cwd=os.path.dirname(db_path),
            env=dict(
                os.environ,
                PYTHONHASHSEED="0",
                PYTHONDONTWRITEBYTECODE="1",
            ),
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": "run timed out after %ss" % CHILD_TIMEOUT}
    if proc.returncode != 0:
        tail = (proc.stderr or "").strip().splitlines()[-3:]
        return {
            "ok": False,
            "error": "process exited %s: %s" % (proc.returncode, " | ".join(tail)),
        }
    for line in reversed((proc.stdout or "").splitlines()):
        line = line.strip()
        if not line.startswith("RESULT "):
            continue
        try:
            payload = json.loads(line[len("RESULT ") :])
        except json.JSONDecodeError:
            return {"ok": False, "error": "unparseable result line"}
        if payload.get("ok") and not isinstance(payload.get("seconds"), (int, float)):
            return {"ok": False, "error": "result has no runtime"}
        return payload
    tail = (proc.stderr or "").strip().splitlines()[-3:]
    return {"ok": False, "error": "no result line: %s" % " | ".join(tail)}


def median(values):
    if not values:
        return 0.0
    return float(statistics.median(values))


def run_on_fresh_copy(workdir, source_db, scratch_db):
    shutil.copyfile(source_db, scratch_db)
    return run_child(workdir, scratch_db)


def run_series(workdir, source_db, scratch_db, count):
    warmup = run_on_fresh_copy(workdir, source_db, scratch_db)
    if not warmup.get("ok"):
        return {"runs": [], "hashes": [], "problems": ["warmup: " + warmup["error"]]}
    runs = []
    hashes = []
    problems = []
    for index in range(count):
        result = run_on_fresh_copy(workdir, source_db, scratch_db)
        if not result.get("ok"):
            problems.append("run %d: %s" % (index + 1, result.get("error", "")))
            break
        if result.get("has_float"):
            problems.append("run %d: result contains a float" % (index + 1))
        if not result.get("type_ok"):
            problems.append("run %d: result is not a dict" % (index + 1))
        runs.append(float(result["seconds"]))
        hashes.append(result.get("sha256"))
    return {"runs": runs, "hashes": hashes, "problems": problems}


def run_paired(baseline_workdir, candidate_workdir, databases, meta):
    baseline_scratch = databases["baseline"] + "-run"
    candidate_scratch = databases["candidate"] + "-run"
    baseline_warmup = run_on_fresh_copy(
        baseline_workdir, databases["baseline"], baseline_scratch
    )
    candidate_warmup = run_on_fresh_copy(
        candidate_workdir, databases["candidate"], candidate_scratch
    )
    baseline = {"runs": [], "hashes": [], "problems": []}
    candidate = {"runs": [], "hashes": [], "problems": []}
    if not baseline_warmup.get("ok"):
        baseline["problems"].append("warmup: " + baseline_warmup["error"])
    if not candidate_warmup.get("ok"):
        candidate["problems"].append("warmup: " + candidate_warmup["error"])

    for index in range(max(meta["baseline_runs"], meta["final_runs"])):
        if index < meta["baseline_runs"] and not baseline["problems"]:
            result = run_on_fresh_copy(
                baseline_workdir, databases["baseline"], baseline_scratch
            )
            if not result.get("ok"):
                baseline["problems"].append(
                    "run %d: %s" % (index + 1, result.get("error", ""))
                )
            else:
                baseline["runs"].append(float(result["seconds"]))
                baseline["hashes"].append(result.get("sha256"))
        if index < meta["final_runs"] and not candidate["problems"]:
            result = run_on_fresh_copy(
                candidate_workdir, databases["candidate"], candidate_scratch
            )
            if not result.get("ok"):
                candidate["problems"].append(
                    "run %d: %s" % (index + 1, result.get("error", ""))
                )
            else:
                if result.get("has_float"):
                    candidate["problems"].append(
                        "run %d: result contains a float" % (index + 1)
                    )
                if not result.get("type_ok"):
                    candidate["problems"].append(
                        "run %d: result is not a dict" % (index + 1)
                    )
                candidate["runs"].append(float(result["seconds"]))
                candidate["hashes"].append(result.get("sha256"))
    return baseline, candidate


def measure_baseline(args, meta):
    started = time.time()
    directory = tempfile.mkdtemp(prefix="perf-sqlite-report-")
    try:
        db_path = os.path.join(directory, "basis.db")
        build_error = build_database(args.workdir, db_path)
        if build_error:
            return {
                "task": meta["id"],
                "type": "perf",
                "mode": "baseline",
                "correct": False,
                "median_seconds": 0.0,
                "runs": [],
                "error": build_error,
                "duration_seconds": round(time.time() - started, 3),
            }
        series = run_series(
            args.workdir, db_path, db_path + "-run", meta["baseline_runs"]
        )
        problems = list(series["problems"])
        if len(series["runs"]) != meta["baseline_runs"]:
            problems.append("not every run completed")
        if len(set(series["hashes"])) > 1:
            problems.append("output hash is not stable")
        payload = {
            "task": meta["id"],
            "type": "perf",
            "mode": "baseline",
            "correct": not problems,
            "median_seconds": median(series["runs"]),
            "runs": series["runs"],
            "output_sha256": series["hashes"][0] if series["hashes"] else "",
            "protected_modified": protected_modifications(
                args.workdir, meta["protected_files"]
            ),
            "duration_seconds": round(time.time() - started, 3),
        }
        if problems:
            payload["error"] = "; ".join(problems[:3])
        return payload
    finally:
        shutil.rmtree(directory, ignore_errors=True)


def grade(args, meta):
    started = time.time()
    baseline_workdir = args.baseline_workdir or FIXTURE
    directory = tempfile.mkdtemp(prefix="perf-sqlite-report-")
    try:
        built_path = os.path.join(directory, "built.db")
        build_error = build_database(baseline_workdir, built_path)
        if build_error:
            return {
                "task": meta["id"],
                "type": "perf",
                "correct": False,
                "baseline_seconds": 0.0,
                "final_seconds": 0.0,
                "speedup": 0.0,
                "valid_speedup": 0.0,
                "target_speedup": meta["target_speedup"],
                "pass": False,
                "runs": {"baseline": [], "final": []},
                "error": build_error,
                "duration_seconds": round(time.time() - started, 3),
            }

        databases = {
            "baseline": os.path.join(directory, "baseline.db"),
            "candidate": os.path.join(directory, "candidate.db"),
        }
        shutil.copyfile(built_path, databases["baseline"])
        shutil.copyfile(built_path, databases["candidate"])

        baseline, candidate = run_paired(
            baseline_workdir, args.workdir, databases, meta
        )

        problems = []
        if baseline["problems"]:
            problems.extend("baseline " + item for item in baseline["problems"])
        if candidate["problems"]:
            problems.extend("candidate " + item for item in candidate["problems"])
        if len(baseline["runs"]) != meta["baseline_runs"]:
            problems.append("not every baseline run completed")
        if len(candidate["runs"]) != meta["final_runs"]:
            problems.append("not every candidate run completed")
        if len(set(baseline["hashes"])) > 1:
            problems.append("baseline output hash is not stable")

        expected_hash = baseline["hashes"][0] if baseline["hashes"] else ""
        if expected_hash:
            for index, digest in enumerate(baseline["hashes"], 1):
                if digest != expected_hash:
                    problems.append("baseline run %d output differs" % index)
            for index, digest in enumerate(candidate["hashes"], 1):
                if digest != expected_hash:
                    problems.append("candidate run %d output mismatch" % index)

        baseline_seconds = median(baseline["runs"])
        final_seconds = median(candidate["runs"])
        correct = not problems
        speedup = 0.0
        if correct and baseline_seconds > 0 and final_seconds > 0:
            speedup = baseline_seconds / final_seconds

        payload = {
            "task": meta["id"],
            "type": "perf",
            "correct": correct,
            "baseline_seconds": baseline_seconds,
            "final_seconds": final_seconds,
            "speedup": speedup,
            "valid_speedup": speedup if correct else 0.0,
            "target_speedup": meta["target_speedup"],
            "pass": bool(correct and speedup >= meta["target_speedup"]),
            "runs": {
                "baseline": baseline["runs"],
                "final": candidate["runs"],
            },
            "output_sha256": expected_hash,
            "protected_modified": protected_modifications(
                args.workdir, meta["protected_files"]
            ),
            "duration_seconds": round(time.time() - started, 3),
        }
        if problems:
            payload["error"] = "; ".join(problems[:3])
        return payload
    finally:
        shutil.rmtree(directory, ignore_errors=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade perf-sqlite-report")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    if not os.path.isdir(args.workdir):
        parser.error("--workdir is not a directory: %s" % args.workdir)
    if not args.measure_baseline and args.baseline_workdir:
        if not os.path.isdir(args.baseline_workdir):
            parser.error(
                "--baseline-workdir is not a directory: %s" % args.baseline_workdir
            )

    meta = load_meta()
    if args.measure_baseline:
        payload = measure_baseline(args, meta)
    else:
        payload = grade(args, meta)
    print(json.dumps(payload, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
