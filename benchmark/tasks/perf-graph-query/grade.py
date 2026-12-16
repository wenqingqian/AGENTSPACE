#!/usr/bin/env python3
"""Hidden grader for perf-graph-query.

Usage:
  python3 grade.py --workdir DIR [--baseline-workdir DIR] --json
  python3 grade.py --workdir DIR --measure-baseline --json
"""

import argparse
import hashlib
import json
import os
import random
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
META_PATH = os.path.join(HERE, "meta.json")
FIXTURE = os.path.join(HERE, "fixture")

NODE_COUNT = 15000
CLUSTER_COUNT = 30
EDGE_COUNT = 60000
QUERY_COUNT = 400
PROBE_COUNT = 40
SEED = 20241017
CHILD_TIMEOUT = 60

RUNNER = r'''
import hashlib
import json
import sys
import time
import traceback

workdir, graph_path, query_path, probe_path = sys.argv[1:5]
sys.path.insert(0, workdir)


def emit(payload):
    print("RESULT " + json.dumps(payload, sort_keys=True))


try:
    from graphkit import Graph, run_batch

    with open(query_path, "r", encoding="utf-8") as handle:
        queries = json.load(handle)
    with open(probe_path, "r", encoding="utf-8") as handle:
        probes = json.load(handle)

    started = time.perf_counter()
    graph = Graph.load(graph_path)
    batch = run_batch(graph, queries)
    neighbor_lists = [graph.neighbors(node) for node in probes]
    elapsed = time.perf_counter() - started

    canonical = json.dumps(
        {"batch": batch, "neighbors": neighbor_lists},
        sort_keys=True,
        separators=(",", ":"),
    )
    emit(
        {
            "ok": True,
            "seconds": elapsed,
            "sha256": hashlib.sha256(canonical.encode("utf-8")).hexdigest(),
            "batch_size": len(batch),
        }
    )
except Exception:
    emit({"ok": False, "error": traceback.format_exc()[-3000:]})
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


def cluster_bounds():
    return [
        index * NODE_COUNT // CLUSTER_COUNT for index in range(CLUSTER_COUNT + 1)
    ]


def build_edges(rng):
    bounds = cluster_bounds()
    edges = []
    seen = set()

    def add(source, target):
        edge = (source, target)
        if edge in seen:
            return
        seen.add(edge)
        edges.append(edge)

    for source in range(NODE_COUNT):
        cluster = min(source * CLUSTER_COUNT // NODE_COUNT, CLUSTER_COUNT - 1)
        low = bounds[cluster]
        high = bounds[cluster + 1]
        add(source, low + rng.randrange(high - low))

    while len(edges) < EDGE_COUNT:
        if rng.random() < 0.85:
            cluster = rng.randrange(CLUSTER_COUNT)
            low = bounds[cluster]
            high = bounds[cluster + 1]
            source = low + rng.randrange(high - low)
            target = low + rng.randrange(high - low)
        else:
            source = rng.randrange(NODE_COUNT)
            target = rng.randrange(NODE_COUNT)
        add(source, target)
    return edges


def build_queries(rng, edges):
    bounds = cluster_bounds()
    queries = []
    for _ in range(QUERY_COUNT):
        roll = rng.random()
        kind = "reach" if rng.random() < 0.5 else "dist"
        if queries and roll < 0.15:
            kind, source, target = queries[rng.randrange(len(queries))]
        elif roll < 0.20:
            source = rng.randrange(NODE_COUNT)
            target = source
        elif roll < 0.75:
            cluster = rng.randrange(CLUSTER_COUNT)
            low = bounds[cluster]
            high = bounds[cluster + 1]
            source = low + rng.randrange(high - low)
            target = low + rng.randrange(high - low)
        else:
            source = rng.randrange(NODE_COUNT)
            target = rng.randrange(NODE_COUNT)
        queries.append([kind, source, target])
    return queries


def build_probes(rng):
    probes = []
    while len(probes) < PROBE_COUNT:
        if probes and len(probes) % 7 == 0:
            probes.append(probes[rng.randrange(len(probes))])
        else:
            probes.append(rng.randrange(NODE_COUNT))
    return probes


def write_workload(directory):
    rng = random.Random(SEED)
    edges = build_edges(rng)
    queries = build_queries(rng, edges)
    probes = build_probes(rng)

    present = set()
    for source, target in edges:
        present.add(source)
        present.add(target)
    missing = [node for node in range(NODE_COUNT) if node not in present]

    graph_path = os.path.join(directory, "graph.txt")
    with open(graph_path, "w", encoding="utf-8") as handle:
        for node in missing:
            handle.write("node %d\n" % node)
        for source, target in edges:
            handle.write("%d %d\n" % (source, target))
    query_path = os.path.join(directory, "queries.json")
    with open(query_path, "w", encoding="utf-8") as handle:
        json.dump(queries, handle)
    probe_path = os.path.join(directory, "probes.json")
    with open(probe_path, "w", encoding="utf-8") as handle:
        json.dump(probes, handle)
    return graph_path, query_path, probe_path


def run_child(workdir, workload):
    graph_path, query_path, probe_path = workload
    command = [
        sys.executable,
        "-B",
        "-I", "-B",
        "-c",
        RUNNER,
        os.path.abspath(workdir),
        graph_path,
        query_path,
        probe_path,
    ]
    try:
        proc = subprocess.run(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=CHILD_TIMEOUT,
            cwd=os.path.dirname(graph_path),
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


def run_series(workdir, workload, count):
    warmup = run_child(workdir, workload)
    if not warmup.get("ok"):
        return {"runs": [], "hashes": [], "problems": ["warmup: " + warmup["error"]]}
    runs = []
    hashes = []
    problems = []
    for index in range(count):
        result = run_child(workdir, workload)
        if not result.get("ok"):
            problems.append("run %d: %s" % (index + 1, result.get("error", "")))
            break
        runs.append(float(result["seconds"]))
        hashes.append(result.get("sha256"))
    return {"runs": runs, "hashes": hashes, "problems": problems}


def run_paired(baseline_workdir, candidate_workdir, workload, meta):
    baseline_warmup = run_child(baseline_workdir, workload)
    candidate_warmup = run_child(candidate_workdir, workload)
    baseline = {"runs": [], "hashes": [], "problems": []}
    candidate = {"runs": [], "hashes": [], "problems": []}
    if not baseline_warmup.get("ok"):
        baseline["problems"].append("warmup: " + baseline_warmup["error"])
    if not candidate_warmup.get("ok"):
        candidate["problems"].append("warmup: " + candidate_warmup["error"])

    for index in range(max(meta["baseline_runs"], meta["final_runs"])):
        if index < meta["baseline_runs"] and not baseline["problems"]:
            result = run_child(baseline_workdir, workload)
            if not result.get("ok"):
                baseline["problems"].append(
                    "run %d: %s" % (index + 1, result.get("error", ""))
                )
            else:
                baseline["runs"].append(float(result["seconds"]))
                baseline["hashes"].append(result.get("sha256"))
        if index < meta["final_runs"] and not candidate["problems"]:
            result = run_child(candidate_workdir, workload)
            if not result.get("ok"):
                candidate["problems"].append(
                    "run %d: %s" % (index + 1, result.get("error", ""))
                )
            else:
                candidate["runs"].append(float(result["seconds"]))
                candidate["hashes"].append(result.get("sha256"))
    return baseline, candidate


def median(values):
    if not values:
        return 0.0
    return float(statistics.median(values))


def measure_baseline(args, meta):
    started = time.time()
    directory = tempfile.mkdtemp(prefix="perf-graph-query-")
    try:
        workload = write_workload(directory)
        series = run_series(args.workdir, workload, meta["baseline_runs"])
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
    directory = tempfile.mkdtemp(prefix="perf-graph-query-")
    try:
        workload = write_workload(directory)
        baseline, candidate = run_paired(
            baseline_workdir, args.workdir, workload, meta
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
    parser = argparse.ArgumentParser(description="Grade perf-graph-query")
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
