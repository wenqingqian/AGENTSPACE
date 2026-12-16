#!/usr/bin/env python3
"""Hidden grader for perf-inverted-index.

Usage:
  python3 grade.py --workdir DIR --baseline-workdir DIR --json
  python3 grade.py --workdir DIR --measure-baseline --json
"""

import argparse
import json
import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from grader import workload  # noqa: E402

META_PATH = os.path.join(HERE, "meta.json")
CHILD_TIMEOUT = 60


def load_meta():
    with open(META_PATH, "r", encoding="utf-8") as handle:
        return json.load(handle)


def sha256_file(path):
    import hashlib

    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def protected_modifications(workdir, protected):
    changed = []
    for relative in protected:
        candidate = os.path.join(workdir, relative)
        pristine = os.path.join(HERE, "fixture", relative)
        if not os.path.isfile(candidate):
            changed.append(relative)
            continue
        if not os.path.isfile(pristine) or sha256_file(candidate) != sha256_file(pristine):
            changed.append(relative)
    return changed


def run_child(workdir, data_path):
    """Run one measured workload pass in a fresh interpreter."""
    driver = (
        "import sys\n"
        "sys.path.insert(0, %r)\n"
        "from grader.workload import child_main\n"
        "child_main(%r, %r)\n"
        % (HERE, os.path.abspath(workdir), data_path)
    )
    try:
        proc = subprocess.run(
            [sys.executable, "-I", "-B", "-c", driver],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=CHILD_TIMEOUT,
            cwd=os.path.dirname(data_path),
        )
    except subprocess.TimeoutExpired:
        return {"error": "child timed out after %ss" % CHILD_TIMEOUT}
    if proc.returncode != 0:
        tail = (proc.stderr or "").strip().splitlines()[-3:]
        return {"error": "child exited %s: %s" % (proc.returncode, " | ".join(tail))}
    for line in reversed((proc.stdout or "").splitlines()):
        line = line.strip()
        if not line.startswith("RESULT "):
            continue
        try:
            payload = json.loads(line[len("RESULT ") :])
        except json.JSONDecodeError:
            return {"error": "unparseable child result: %s" % line[:200]}
        if not isinstance(payload.get("seconds"), (int, float)):
            return {"error": "child result has no runtime"}
        return payload
    return {"error": "child produced no RESULT line"}


def median(values):
    if not values:
        return 0.0
    return float(statistics.median(values))


def build_workspace():
    directory = tempfile.mkdtemp(prefix="perf-inverted-index-")
    data_path = os.path.join(directory, "workload.json")
    dataset = workload.write_dataset(data_path)
    expected_hash = workload.canonical_hash(workload.oracle_results(dataset))
    return directory, data_path, expected_hash


def measure_baseline(args, meta):
    started = time.time()
    directory, data_path, expected_hash = build_workspace()
    try:
        run_child(args.workdir, data_path)  # warmup
        runs = []
        problems = []
        for index in range(meta["baseline_runs"]):
            result = run_child(args.workdir, data_path)
            if "error" in result:
                problems.append("run %d: %s" % (index + 1, result["error"]))
                continue
            runs.append(float(result["seconds"]))
            if result.get("sha256") != expected_hash:
                problems.append("run %d: result mismatch" % (index + 1))
        payload = {
            "task": meta["id"],
            "type": "perf",
            "mode": "baseline",
            "correct": not problems and len(runs) == meta["baseline_runs"],
            "median_seconds": median(runs),
            "runs": runs,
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


def grade(args, meta):
    started = time.time()
    directory, data_path, expected_hash = build_workspace()
    try:
        baseline_runs = []
        final_runs = []
        baseline_hashes = []
        final_hashes = []
        problems = []

        run_child(args.baseline_workdir, data_path)  # warmup pristine
        run_child(args.workdir, data_path)  # warmup candidate

        for index in range(max(meta["baseline_runs"], meta["final_runs"])):
            if index < meta["baseline_runs"]:
                result = run_child(args.baseline_workdir, data_path)
                if "error" in result:
                    problems.append("baseline run %d: %s" % (index + 1, result["error"]))
                else:
                    baseline_runs.append(float(result["seconds"]))
                    baseline_hashes.append(result.get("sha256"))
            if index < meta["final_runs"]:
                result = run_child(args.workdir, data_path)
                if "error" in result:
                    problems.append("final run %d: %s" % (index + 1, result["error"]))
                else:
                    final_runs.append(float(result["seconds"]))
                    final_hashes.append(result.get("sha256"))

        if any(item != expected_hash for item in baseline_hashes):
            problems.append("pristine output does not match the spec oracle")
        if any(item != expected_hash for item in final_hashes):
            problems.append("candidate output does not match the spec oracle")
        if baseline_hashes and final_hashes and baseline_hashes[0] != final_hashes[0]:
            problems.append("candidate output differs from pristine output")
        if len(baseline_runs) != meta["baseline_runs"]:
            problems.append("not every baseline run completed")
        if len(final_runs) != meta["final_runs"]:
            problems.append("not every candidate run completed")

        baseline_seconds = median(baseline_runs)
        final_seconds = median(final_runs)
        correct = not problems
        speedup = 0.0
        if baseline_seconds > 0 and final_seconds > 0:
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
            "runs": {"baseline": baseline_runs, "final": final_runs},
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
    parser = argparse.ArgumentParser(description="Grade a performance task")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    meta = load_meta()
    if args.measure_baseline:
        payload = measure_baseline(args, meta)
    else:
        if not args.baseline_workdir:
            parser.error("--baseline-workdir is required unless --measure-baseline")
        payload = grade(args, meta)
    print(json.dumps(payload, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:  # noqa: BLE001 - infrastructure failure, not a grade
        print("grader infrastructure error: %s" % (exc,), file=sys.stderr)
        sys.exit(2)
