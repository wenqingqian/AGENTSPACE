#!/usr/bin/env python3
"""Verify benchmark task packages before they are used in an evaluation.

A task is accepted only when:
  * the layout matches benchmark/CONTRACT.md;
  * its hidden tests fail on the pristine fixture (bugfix: zero fixed);
  * its reference solution passes every hidden test (bugfix: all fixed);
  * the performance baseline is correct and the reference reaches the target.

Usage:
  python3 benchmark/lib/verify-task.py --all
  python3 benchmark/lib/verify-task.py --task-dir benchmark/tasks/bugfix-config-cli
"""

import argparse
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
TASKS_DIR = os.path.join(ROOT, "tasks")


def die(msg):
    print("FAIL: " + msg, file=sys.stderr)
    return 1


def load_json(path):
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def parse_grader_json(stdout):
    """The contract promises one JSON object; tolerate stray log lines."""
    text = stdout.strip()
    if not text:
        raise ValueError("empty stdout")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        for line in reversed(text.splitlines()):
            line = line.strip()
            if not line.startswith("{"):
                continue
            try:
                return json.loads(line)
            except json.JSONDecodeError:
                continue
    raise ValueError("no JSON object in grader stdout: " + text[:400])


def run_grader(grade_py, args, timeout):
    cmd = [sys.executable, grade_py] + args + ["--json"]
    started = time.time()
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            env=dict(
                os.environ,
                PYTHONHASHSEED="0",
                PYTHONDONTWRITEBYTECODE="1",
            ),
        )
    except subprocess.TimeoutExpired:
        raise RuntimeError("grader timed out after %ss: %s" % (timeout, " ".join(cmd)))
    elapsed = time.time() - started
    if proc.returncode != 0:
        raise RuntimeError(
            "grader exited %s after %.1fs\ncmd: %s\nstderr: %s"
            % (proc.returncode, elapsed, " ".join(cmd), proc.stderr[-2000:])
        )
    try:
        payload = parse_grader_json(proc.stdout)
    except ValueError as exc:
        raise RuntimeError("%s\nstderr: %s" % (exc, proc.stderr[-2000:]))
    return payload, elapsed, proc.stderr


def check_layout(task_dir, meta):
    problems = []
    for name in ("meta.json", "task.md", "fixture", "reference", "grade.py"):
        if not os.path.exists(os.path.join(task_dir, name)):
            problems.append("missing " + name)
    if problems:
        return problems

    fixture = os.path.join(task_dir, "fixture")
    forbidden = ("meta.json", "grade.py", "reference", "AGENTSPACE", "AGENTS.md")
    for name in forbidden:
        if os.path.exists(os.path.join(fixture, name)):
            problems.append("fixture must not contain " + name)
    if os.path.isdir(os.path.join(fixture, ".git")):
        problems.append("fixture must not contain .git")
    track = meta.get("track", "main")
    if track not in ("main", "handoff"):
        problems.append("meta.track must be main or handoff")
    if track == "handoff" and not os.path.isfile(os.path.join(task_dir, "handoff_brief.md")):
        problems.append("handoff task needs handoff_brief.md")
    handoff = meta.get("handoff")
    if handoff is not None:
        if not isinstance(handoff, dict):
            problems.append("meta.handoff must be an object")
        else:
            for key in ("session_a_minutes", "session_b_minutes"):
                if key in handoff and (not isinstance(handoff[key], int) or handoff[key] < 1):
                    problems.append("meta.handoff.%s must be a positive integer" % key)

    if meta.get("type") == "bugfix":
        bugs = meta.get("bugs")
        if not isinstance(bugs, list) or not bugs:
            problems.append("bugfix task needs a non-empty bugs list")
        else:
            ids = [b.get("id") for b in bugs if isinstance(b, dict)]
            if len(ids) != len(bugs) or len(set(ids)) != len(ids):
                problems.append("bug ids must be unique and present")
    elif meta.get("type") == "perf":
        target = meta.get("target_speedup")
        if not isinstance(target, (int, float)) or target < 5:
            problems.append("perf target_speedup must be >= 5")
        if not isinstance(meta.get("baseline_runs"), int) or meta["baseline_runs"] < 1:
            problems.append("perf baseline_runs must be a positive integer")
        if not isinstance(meta.get("final_runs"), int) or meta["final_runs"] < 1:
            problems.append("perf final_runs must be a positive integer")
    else:
        problems.append("meta.type must be bugfix or perf")
    return problems


def verify_task(task_dir, timeout, allow_missing_reference):
    task_dir = os.path.abspath(task_dir)
    name = os.path.basename(task_dir)
    meta_path = os.path.join(task_dir, "meta.json")
    if not os.path.isfile(meta_path):
        problem = name + ": meta.json missing"
        print("   FAIL: " + problem, file=sys.stderr)
        return [problem]
    meta = load_json(meta_path)
    problems = []
    if meta.get("id") != name:
        problems.append("%s: meta.id %r != directory name" % (name, meta.get("id")))
    problems.extend("%s: %s" % (name, p) for p in check_layout(task_dir, meta))
    if problems:
        for problem in problems:
            print("   FAIL: " + problem, file=sys.stderr)
        return problems

    grade_py = os.path.join(task_dir, "grade.py")
    fixture = os.path.join(task_dir, "fixture")
    reference = os.path.join(task_dir, "reference")
    has_reference = os.path.isdir(reference)

    print("== %s (%s)" % (name, meta["type"]))
    try:
        if meta["type"] == "bugfix":
            base, elapsed, _ = run_grader(
                grade_py, ["--workdir", fixture, "--measure-baseline"], timeout
            )
            total = len(meta["bugs"])
            if base.get("type") != "bugfix":
                problems.append("%s: baseline type is %r" % (name, base.get("type")))
            if base.get("total") != total:
                problems.append(
                    "%s: grader total %r != meta bugs %r"
                    % (name, base.get("total"), total)
                )
            if base.get("fixed") != 0:
                fixed = [d.get("id") for d in base.get("details", []) if d.get("fixed")]
                problems.append(
                    "%s: pristine fixture already passes hidden tests: %s"
                    % (name, ", ".join(str(x) for x in fixed))
                )
            print("   pristine: %s/%s fixed (%.1fs)" % (base.get("fixed"), total, elapsed))

            if has_reference:
                ref, elapsed, _ = run_grader(grade_py, ["--workdir", reference], timeout)
                if ref.get("fixed") != total:
                    failed = [
                        d.get("id") for d in ref.get("details", []) if not d.get("fixed")
                    ]
                    problems.append(
                        "%s: reference fixes %r/%r, still failing: %s"
                        % (name, ref.get("fixed"), total, ", ".join(map(str, failed)))
                    )
                print("   reference: %s/%s fixed (%.1fs)" % (ref.get("fixed"), total, elapsed))
            elif not allow_missing_reference:
                problems.append("%s: reference/ missing (required to prove solvability)" % name)
        else:
            target = float(meta["target_speedup"])
            base, elapsed, _ = run_grader(
                grade_py, ["--workdir", fixture, "--measure-baseline"], timeout
            )
            if base.get("type") != "perf" or base.get("mode") != "baseline":
                problems.append("%s: measure-baseline did not return perf baseline mode" % name)
            if not base.get("correct"):
                problems.append("%s: pristine fixture fails its own hidden workload" % name)
            if not isinstance(base.get("median_seconds"), (int, float)) or base["median_seconds"] <= 0:
                problems.append("%s: invalid baseline median_seconds" % name)
            print(
                "   pristine: correct=%s median=%.3fs (%.1fs)"
                % (base.get("correct"), base.get("median_seconds", -1), elapsed)
            )

            if has_reference:
                ref, elapsed, _ = run_grader(
                    grade_py,
                    ["--workdir", reference, "--baseline-workdir", fixture],
                    timeout,
                )
                if not ref.get("correct"):
                    problems.append("%s: reference fails correctness" % name)
                speedup = ref.get("speedup")
                if not isinstance(speedup, (int, float)) or speedup < target:
                    problems.append(
                        "%s: reference speedup %r < target %r"
                        % (name, speedup, target)
                    )
                print(
                    "   reference: correct=%s speedup=%.2fx target=%.1fx (%.1fs)"
                    % (ref.get("correct"), float(speedup or 0), target, elapsed)
                )
            elif not allow_missing_reference:
                problems.append("%s: reference/ missing (required to prove the target)" % name)
    except Exception as exc:  # noqa: BLE001 - the verifier reports, never crashes
        problems.append("%s: %s" % (name, exc))

    if problems:
        for problem in problems:
            print("   FAIL: " + problem, file=sys.stderr)
        return problems
    print("   PASS")
    return []


def discover_tasks():
    if not os.path.isdir(TASKS_DIR):
        return []
    found = []
    for name in sorted(os.listdir(TASKS_DIR)):
        path = os.path.join(TASKS_DIR, name)
        if os.path.isfile(os.path.join(path, "meta.json")):
            found.append(path)
    return found


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--task-dir", action="append", default=[])
    parser.add_argument("--all", action="store_true", help="verify every task under benchmark/tasks/")
    parser.add_argument("--timeout", type=int, default=600, help="per grader invocation")
    parser.add_argument(
        "--allow-missing-reference",
        action="store_true",
        help="accept tasks without reference/ (development only)",
    )
    args = parser.parse_args(argv)

    task_dirs = list(args.task_dir)
    if args.all:
        task_dirs.extend(discover_tasks())
    if not task_dirs:
        parser.error("pass --all or at least one --task-dir")

    all_problems = []
    for task_dir in task_dirs:
        all_problems.extend(verify_task(task_dir, args.timeout, args.allow_missing_reference))

    print("")
    if all_problems:
        print("verify-task: FAIL (%d problem(s))" % len(all_problems))
        return 1
    print("verify-task: PASS (%d task(s))" % len(task_dirs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
