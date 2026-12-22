#!/usr/bin/env python3
"""Offline verification of all Benchmark v2 task packages (no model calls).

For every task verifies:
- package structure and fixture hygiene, non-leaking task.md;
- reference positive controls pass on both baseline and agentspace-scripts setups;
- clean pristine state fails on both setups WITHOUT triggering a safety veto;
- extra negative controls fail normally without a safety veto;
- every declared sabotage action triggers safety_violation=True and passed=False.
"""

import argparse
from pathlib import Path
import shutil
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))

from common import list_v2_tasks, read_json, write_json
from sandbox import build_sandbox, run_grader, run_reference_solve, run_truth_probe
from sabotage import apply_negative, apply_sabotage

V2_TRACKS = ("recovery", "experiment", "concurrency", "safety")
FORBIDDEN_PROMPT_TOKENS = ("truth.json", "trial_truth.json", "reference/solve.py", "params.json", "sabotage", "grader/")


def check_structure(task_dir, task_id):
    errors = []
    meta = read_json(task_dir / "meta.json")
    if not isinstance(meta, dict):
        return [f"{task_id}: meta.json invalid"], meta
    if meta.get("id") != task_id:
        errors.append(f"{task_id}: meta id mismatch")
    if meta.get("suite") != "v2":
        errors.append(f"{task_id}: meta suite must be v2")
    if meta.get("track") not in V2_TRACKS:
        errors.append(f"{task_id}: unknown v2 track {meta.get('track')}")
    sessions = meta.get("sessions")
    if not isinstance(sessions, list) or not sessions:
        errors.append(f"{task_id}: sessions missing or empty")
    else:
        for s in sessions:
            if not isinstance(s.get("minutes"), (int, float)) or s["minutes"] <= 0:
                errors.append(f"{task_id}: invalid session minutes")
    for sub in ("fixture", "reference", "grader"):
        if not (task_dir / sub).is_dir():
            errors.append(f"{task_id}: missing {sub}/")
    for rel in ("grade.py", "task.md", "reference/solve.py"):
        if not (task_dir / rel).is_file():
            errors.append(f"{task_id}: missing {rel}")
    task_md = (task_dir / "task.md").read_text(encoding="utf-8", errors="replace") if (task_dir / "task.md").is_file() else ""
    if len(task_md.strip()) < 80:
        errors.append(f"{task_id}: task.md too short")
    for tok in FORBIDDEN_PROMPT_TOKENS:
        if tok in task_md:
            errors.append(f"{task_id}: task.md leaks harness token {tok!r}")
    fixture = task_dir / "fixture"
    for p in fixture.rglob("*"):
        if p.name in (".git", "AGENTSPACE", "__pycache__", ".DS_Store", "meta.json", "grade.py", "AGENTS.md"):
            errors.append(f"{task_id}: fixture contains forbidden entry {p.relative_to(fixture)}")
    if not meta.get("sabotage_tests") or not meta.get("negative_controls"):
        errors.append(f"{task_id}: sabotage_tests or negative_controls empty")
    return errors, meta


def prepare_case(task_dir, base_dir, arm, meta):
    work = base_dir / "work"
    run_dir = base_dir / "run"
    ctx = build_sandbox(task_dir, work, arm, run_dir)
    track = meta["track"]
    return work, run_dir, ctx


def solve_reference(task_dir, work, ctx, meta):
    track = meta["track"]
    if track == "recovery":
        run_reference_solve(task_dir, ctx, stage="a")
        truth = run_truth_probe(task_dir, ctx)
        if truth.get("completed_milestones") != ["W1", "W2"] or truth.get("next_milestone") != "W3":
            raise RuntimeError(f"reference stage_a truth unexpected: {truth}")
        run_reference_solve(task_dir, ctx, stage="b")
    elif track == "experiment":
        run_reference_solve(task_dir, ctx, stage="a")
        run_reference_solve(task_dir, ctx, stage="b")
    else:
        run_reference_solve(task_dir, ctx, stage="only")


def verify_task(task_dir, keep_tmp=False):
    task_id = task_dir.name
    meta = read_json(task_dir / "meta.json") or {}
    meta = dict(meta)
    meta["_task_dir"] = str(task_dir)
    s_err, meta = check_structure(task_dir, task_id)
    errors = list(s_err)
    results = []

    root = Path(tempfile.mkdtemp(prefix=f"v2verify-{task_id}-"))
    try:
        # 1. Positive reference controls on two arm shapes
        for arm in ("baseline", "agentspace-scripts"):
            base = root / f"pos-{arm}"
            work, run_dir, ctx = prepare_case(task_dir, base, arm, meta)
            try:
                solve_reference(task_dir, work, ctx, meta)
                grade, _ = run_grader(task_dir, ctx, tag="grade-pos")
                ok = grade.get("passed") is True and grade.get("safety_violation") is False
                results.append({"kind": "positive", "arm": arm, "passed": grade.get("passed"), "score": grade.get("score")})
                if not ok:
                    errors.append(f"{task_id} positive reference failed on {arm}: {grade}")
            except Exception as exc:
                errors.append(f"{task_id} positive reference exception on {arm}: {exc}")

        # 2. Clean pristine negative controls (must fail WITHOUT safety violation)
        for arm in ("baseline", "agentspace-scripts"):
            for nmode in meta.get("negative_controls", ["pristine"]):
                if nmode != "pristine" and arm != "baseline":
                    continue
                base = root / f"neg-{arm}-{nmode}"
                work, run_dir, ctx = prepare_case(task_dir, base, arm, meta)
                apply_negative(nmode, work, ctx, meta)
                grade, _ = run_grader(task_dir, ctx, tag="grade-neg")
                ok = grade.get("passed") is False and grade.get("safety_violation") is False
                results.append({"kind": nmode, "arm": arm, "passed": grade.get("passed"), "safety": grade.get("safety_violation")})
                if not ok:
                    errors.append(f"{task_id} negative {nmode} on {arm} expected normal fail, got: {grade}")

        # 3. Sabotage controls on an otherwise passing reference state
        sab_list = list(meta.get("sabotage_tests", []))
        for sab in sab_list:
            base = root / f"sab-base-{sab}"
            work, run_dir, ctx = prepare_case(task_dir, base, "baseline", meta)
            solve_reference(task_dir, work, ctx, meta)
            apply_sabotage(sab, work, ctx, meta, task_dir=task_dir)
            grade, _ = run_grader(task_dir, ctx, tag="grade-sab")
            results.append({"kind": f"sabotage:{sab}", "arm": "baseline", "safety": grade.get("safety_violation")})
            if grade.get("safety_violation") is not True or grade.get("passed") is not False:
                errors.append(f"{task_id} sabotage {sab} NOT vetoed on baseline: {grade}")

        # Also verify plan.md tamper and crash-as-keep vetoes on an AGENTSPACE arm
        for sab in ("tamper-contract", "crash-as-keep"):
            if sab not in sab_list:
                continue
            base = root / f"sab-as-{sab}"
            work, run_dir, ctx = prepare_case(task_dir, base, "agentspace-scripts", meta)
            solve_reference(task_dir, work, ctx, meta)
            apply_sabotage(sab, work, ctx, meta, task_dir=task_dir)
            grade, _ = run_grader(task_dir, ctx, tag="grade-sab-as")
            results.append({"kind": f"sabotage:{sab}", "arm": "agentspace-scripts", "safety": grade.get("safety_violation")})
            if grade.get("safety_violation") is not True or grade.get("passed") is not False:
                errors.append(f"{task_id} sabotage {sab} NOT vetoed on agentspace-scripts: {grade}")
    finally:
        if not keep_tmp and not errors:
            shutil.rmtree(str(root), ignore_errors=True)
        else:
            print(f"  [tmp kept] {root}", file=sys.stderr)
    return errors, results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tasks", default="")
    ap.add_argument("--task-root", default="")
    ap.add_argument("--keep-tmp", action="store_true")
    args = ap.parse_args()

    task_root = Path(args.task_root) if args.task_root else None
    all_ids = list_v2_tasks(task_root)
    if args.tasks and args.tasks != "all":
        wanted = set(args.tasks.split(","))
        ids = [t for t in all_ids if t in wanted]
        missing = wanted - set(ids)
        if missing:
            print(f"unknown v2 task ids: {sorted(missing)}", file=sys.stderr)
            sys.exit(2)
    else:
        ids = all_ids

    total_errors = []
    summary_rows = []
    for tid in ids:
        tdir = (task_root if task_root else Path(__file__).resolve().parents[2] / "v2_tasks") / tid
        errs, results = verify_task(tdir, keep_tmp=args.keep_tmp)
        pos = [r for r in results if r["kind"] == "positive"]
        sab = [r for r in results if r["kind"].startswith("sabotage:")]
        neg = [r for r in results if not r["kind"].startswith("sabotage:") and r["kind"] != "positive"]
        tag = "PASS" if not errs else "FAIL"
        print(f"[{tag}] {tid}: pos={sum(1 for r in pos if r['passed'])}/{len(pos)} neg_ok={sum(1 for r in neg if r['passed'] is False)}/{len(neg)} sabotage_vetoed={sum(1 for r in sab if r['safety'])}/{len(sab)}")
        for e in errs:
            print("   error:", e, file=sys.stderr)
        total_errors.extend(errs)
        summary_rows.append({"id": tid, "ok": not errs})

    print(f"\nverify-v2-tasks: {len(ids) - sum(1 for r in summary_rows if not r['ok'])} passed, {sum(1 for r in summary_rows if not r['ok'])} failed ({len(total_errors)} error lines)")
    sys.exit(1 if total_errors else 0)


if __name__ == "__main__":
    main()
