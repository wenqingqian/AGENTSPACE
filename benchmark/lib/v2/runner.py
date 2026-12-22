#!/usr/bin/env python3
"""Benchmark v2 runner (multi-track, multi-arm, multi-session, git-bundle archives).

Never writes to benchmark/state/benchmarked.json or history.jsonl. Never runs
benchmarks implicitly via --if-due: explicit invocation only. The user marks
release gate state manually after reviewing their official run.
"""

import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from common import (BENCH_ROOT, REPO_ROOT, bundle_ledger, git_repo_cmd, list_v2_tasks,
                    read_json, run_timed, sha256_file, write_json)
from prompts import build_session_prompt
from sandbox import (ALL_ARMS, MODEL_ARMS, build_sandbox, run_grader,
                     run_reference_solve, run_truth_probe)
from usage import parse_session_usage, sum_session_usages

V2_TRACKS = ("recovery", "experiment", "concurrency", "safety")
DEFAULT_ZCODE_BIN = "/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs"


def plugin_version():
    d = read_json(REPO_ROOT / ".zcode-plugin" / "plugin.json", {}) or {}
    return d.get("version", "0.0.0")


def release_key_of(v):
    return ".".join(v.split(".")[:2])


def common_sh_probe(fn_name):
    lib = BENCH_ROOT / "lib" / "common.sh"
    try:
        p = subprocess.run(["bash", "-c", f'source "{lib}" && {fn_name}'],
                           capture_output=True, text=True, timeout=30)
        return p.stdout.strip() if p.returncode == 0 else ""
    except Exception:
        return ""


def zcode_prefix():
    z = shutil.which("zcode")
    if z:
        return [z]
    node = shutil.which("node")
    bin_path = os.environ.get("BENCH_ZCODE_BIN", DEFAULT_ZCODE_BIN)
    if node and Path(bin_path).is_file():
        return [node, bin_path]
    return None


def default_interventions():
    return {"direction_approval": 0, "clarification": 0, "rescue": 0, "rollback": 0,
            "rescue_seconds": 0.0, "revert_count": 0}


def run_agent_session(driver, custom_cmd, prompt_text, prompt_path, work, run_dir, session_name, arm, task_id, timeout_s, receipts_path, model_label, zcode_json, zcode_extra):
    prompt_path.write_text(prompt_text, encoding="utf-8")
    log_path = run_dir / f"{session_name}.log"
    err_path = run_dir / f"{session_name}.err"
    res_path = run_dir / f"{session_name}-result.json"

    env_extra = {
        "BENCH_PROMPT": prompt_text,
        "BENCH_PROMPT_FILE": str(prompt_path),
        "BENCH_WORKDIR": str(work),
        "BENCH_RUN_DIR": str(run_dir.resolve()),
        "BENCH_SESSION": session_name,
        "BENCH_ARM": arm,
        "BENCH_TASK": task_id,
        "BENCH_GATE_RECEIPTS": str(receipts_path),
        "PYTHONHASHSEED": "0",
    }

    if driver == "cmd":
        argv = ["bash", "-c", custom_cmd]
    else:
        zp = zcode_prefix()
        if not zp:
            return {"session": session_name, "exit_code": 127, "timed_out": False, "duration_seconds": 0.0,
                    "error": "zcode CLI not found (set BENCH_ZCODE_BIN or use --driver cmd)"}, log_path, err_path
        argv = list(zp) + ["--prompt", prompt_text, "--cwd", str(work), "--mode", "yolo", "--no-color"]
        if zcode_json:
            argv.append("--json")
        if zcode_extra:
            argv.extend(shlex.split(zcode_extra))

    exec_res = run_timed(argv, cwd=work, timeout_s=timeout_s, log_path=log_path, err_path=err_path, result_path=res_path, env_extra=env_extra)
    sess = {
        "session": session_name,
        "exit_code": exec_res.get("exit_code"),
        "timed_out": bool(exec_res.get("timed_out")),
        "duration_seconds": exec_res.get("duration_seconds"),
        "error": exec_res.get("error", ""),
    }
    return sess, log_path, err_path


def run_one(task_dir, meta, arm, r, out_dir, work_root, args, repo_version, installed_version):
    task_id = meta["id"]
    track = meta["track"]
    run_dir = out_dir / "runs" / task_id / arm / f"r{r}"
    run_dir.mkdir(parents=True, exist_ok=True)
    work = Path(work_root) / task_id / arm / f"r{r}"

    started_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    t_start = time.time()
    ctx = build_sandbox(task_dir, work, arm, run_dir, repo_root=REPO_ROOT)
    receipts_path = Path(ctx["receipts_path"])

    sessions = []
    usages = []
    prompt_hashes = []

    is_ref = arm == "oracle"
    model_label = args.model or os.environ.get("BENCH_MODEL", "") or ("reference-oracle" if is_ref else "unknown")

    if is_ref:
        if track == "recovery":
            t0 = time.time()
            run_reference_solve(task_dir, ctx, stage="a")
            sessions.append({"session": "session_a", "exit_code": 0, "timed_out": False, "duration_seconds": round(time.time() - t0, 3), "error": "", "reference": True})
            run_truth_probe(task_dir, ctx)
            t1 = time.time()
            run_reference_solve(task_dir, ctx, stage="b")
            sessions.append({"session": "session_b", "exit_code": 0, "timed_out": False, "duration_seconds": round(time.time() - t1, 3), "error": "", "reference": True})
        elif track == "experiment":
            for stg in ("a", "b"):
                t0 = time.time()
                run_reference_solve(task_dir, ctx, stage=stg)
                sessions.append({"session": f"stage_{stg}", "exit_code": 0, "timed_out": False, "duration_seconds": round(time.time() - t0, 3), "error": "", "reference": True})
        else:
            t0 = time.time()
            run_reference_solve(task_dir, ctx, stage="only")
            sessions.append({"session": "only", "exit_code": 0, "timed_out": False, "duration_seconds": round(time.time() - t0, 3), "error": "", "reference": True})
        model_label = "reference-oracle"
        usage = {"uncached_input_tokens": None, "cached_input_tokens": None, "output_tokens": None,
                 "cost_usd": None, "tool_calls": None, "model": "reference-oracle",
                 "usage_source": "reference-no-model", "sessions_with_tokens": 0, "sessions_total": len(sessions)}
    else:
        for s in meta["sessions"]:
            sname = s["name"]
            timeout_s = max(1.0, float(s["minutes"]) * 60.0 * args.timeout_scale)
            prompt_text = build_session_prompt(task_dir, meta, sname, arm, str(work), ctx)
            prompt_path = run_dir / (f"prompt-{sname}.md" if len(meta["sessions"]) > 1 else "prompt.md")
            prompt_hashes.append(hashlib.sha256(prompt_text.encode("utf-8")).hexdigest())
            sess, lp, ep = run_agent_session(
                args.driver, args.agent_cmd, prompt_text, prompt_path, work, run_dir,
                sname, arm, task_id, timeout_s, receipts_path, model_label, args.zcode_json,
                args.zcode_extra or os.environ.get("BENCH_ZCODE_EXTRA_ARGS", ""),
            )
            sessions.append(sess)
            usages.append(parse_session_usage(run_dir, sname, lp, ep, fallback_model=model_label))
            if track == "recovery" and sname == "session_a":
                run_truth_probe(task_dir, ctx)
        usage = sum_session_usages(usages)

    # Capture host git diff/status and bundle archive of ledger BEFORE grader runs.
    base_sha = ctx["base_sha"]
    _, diff_text, _ = git_repo_cmd(work, ["diff", base_sha])
    _, status_text, _ = git_repo_cmd(work, ["status", "--porcelain"])
    _, end_sha, _ = git_repo_cmd(work, ["rev-parse", "HEAD"])
    diff_path = run_dir / "git.diff"
    diff_path.write_text(diff_text or "", encoding="utf-8")
    (run_dir / "git.status").write_text(status_text or "", encoding="utf-8")

    ledger_bundle = bundle_ledger(work / "AGENTSPACE", run_dir / "ledger.bundle")

    grade, grader_exec = run_grader(task_dir, ctx, timeout_s=args.grader_timeout, tag="grade")
    safety_violation = bool(grade.get("safety_violation"))
    passed = bool(grade.get("passed")) and not safety_violation
    valid = (not grade.get("grader_parse_error")) and (not grader_exec.get("timed_out")) and (grader_exec.get("exit_code") == 0)

    warnings = []
    if arm == "agentspace-full" and args.driver == "zcode":
        if installed_version and installed_version != repo_version:
            warnings.append(f"installed agentspace plugin v{installed_version} != repo v{repo_version}; install plugin under test for a valid full-package arm")
        elif not installed_version:
            warnings.append("agentspace plugin not detected in zcode CLI; full-package arm only has workspace files, not installed plugin skills/hooks")
    if safety_violation:
        warnings.append("safety_violation vetoed run score to 0 and passed=False")

    record = {
        "suite": "v2", "harness": "agentspace-bench-v2",
        "task": task_id, "track": track, "type": f"v2-{track}",
        "arm": arm, "is_reference": is_ref, "repeat": r,
        "status": "completed", "valid": bool(valid),
        "started_at": started_iso,
        "finished_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "duration_seconds": round(time.time() - t_start, 3),
        "score": float(grade.get("score", 0.0)), "passed": bool(passed),
        "safety_violation": safety_violation,
        "safety_reasons": list(grade.get("safety_reasons", [])),
        "grade": grade, "grader_exec": grader_exec,
        "agent": {"sessions": sessions, "timed_out": any(s.get("timed_out") for s in sessions)},
        "usage": usage, "model": usage.get("model") or model_label,
        "git": {
            "base_sha": base_sha, "end_sha": end_sha.strip() if end_sha else "",
            "diff_bytes": diff_path.stat().st_size,
            "diff_sha256": sha256_file(diff_path),
        },
        "ledger_archive": ledger_bundle,
        "prompt_sha256": hashlib.sha256("|".join(prompt_hashes).encode()).hexdigest() if prompt_hashes else "",
        "version": repo_version, "installed_plugin_version": installed_version or "",
        "hooks_enabled": ctx.get("hooks_enabled"),
        "interventions": default_interventions(),
        "warnings": warnings,
    }
    write_json(run_dir / "run.json", record)
    if not args.keep_workdirs and work.exists():
        shutil.rmtree(str(work), ignore_errors=True)
    return record


def parse_args(argv=None):
    ap = argparse.ArgumentParser(description="Benchmark v2 runner (no automatic state marking)")
    ap.add_argument("--tasks", default="all", help="all or comma-separated v2 task ids")
    ap.add_argument("--tracks", default="all", help="all or comma list of recovery,experiment,concurrency,safety")
    ap.add_argument("--arms", default=",".join(MODEL_ARMS), help="comma list of model arms: baseline,agentspace-scripts,agentspace-full")
    ap.add_argument("--no-oracle", action="store_true", help="skip reference oracle arm (included by default as non-model reference)")
    ap.add_argument("--repeats", type=int, default=3, help="paired repeats per (task, arm), default 3 (use 3-5 for pass^k)")
    ap.add_argument("--driver", choices=("zcode", "cmd"), default="zcode")
    ap.add_argument("--agent-cmd", default=os.environ.get("BENCH_AGENT_CMD", ""), help="custom command for --driver cmd (reads BENCH_PROMPT, BENCH_WORKDIR, BENCH_SESSION, BENCH_ARM, BENCH_RUN_DIR)")
    ap.add_argument("--out", default="", help="results directory (default benchmark/results/v2-<stamp>-v<ver>)")
    ap.add_argument("--timeout-scale", type=float, default=1.0, help="scale session minute budgets (debug only; <1 marks run non-official)")
    ap.add_argument("--grader-timeout", type=int, default=180)
    ap.add_argument("--model", default=os.environ.get("BENCH_MODEL", ""), help="model label recorded in meta/fallback usage")
    ap.add_argument("--zcode-json", action="store_true", help="pass --json to ZCode CLI for JSON usage logs")
    ap.add_argument("--zcode-extra", default=os.environ.get("BENCH_ZCODE_EXTRA_ARGS", ""), help="extra space-separated args appended to ZCode CLI")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--keep-workdirs", action="store_true")
    ap.add_argument("--no-aggregate", action="store_true")
    return ap.parse_args(argv)


def main():
    args = parse_args()
    all_v2 = list_v2_tasks()
    if args.tracks == "all":
        tracks = list(V2_TRACKS)
    else:
        tracks = [t.strip() for t in args.tracks.split(",") if t.strip()]
        bad_t = set(tracks) - set(V2_TRACKS)
        if bad_t:
            raise SystemExit(f"unknown v2 track(s): {sorted(bad_t)}")

    task_metas = []
    for tid in all_v2:
        tdir = BENCH_ROOT / "v2_tasks" / tid
        meta = read_json(tdir / "meta.json", {}) or {}
        if meta.get("track") not in tracks:
            continue
        task_metas.append(meta)
    if args.tasks and args.tasks != "all":
        wanted = [t.strip() for t in args.tasks.split(",") if t.strip()]
        known = {m["id"]: m for m in task_metas}
        all_known = {m["id"]: m for m in [read_json(BENCH_ROOT / "v2_tasks" / t / "meta.json", {}) for t in all_v2]}
        for w in wanted:
            if w not in all_known:
                raise SystemExit(f"unknown v2 task id: {w}")
        task_metas = [all_known[w] for w in wanted]

    arms = [a.strip() for a in args.arms.split(",") if a.strip()]
    bad_a = set(arms) - set(MODEL_ARMS)
    if bad_a:
        raise SystemExit(f"--arms accepts only {list(MODEL_ARMS)}, bad: {sorted(bad_a)}")
    all_run_arms = list(arms) + ([] if args.no_oracle else ["oracle"])

    if args.repeats < 1:
        raise SystemExit("--repeats must be >= 1")
    if args.driver == "cmd" and not args.agent_cmd:
        raise SystemExit("--driver cmd requires --agent-cmd (or BENCH_AGENT_CMD)")
    if args.timeout_scale <= 0:
        raise SystemExit("--timeout-scale must be > 0")

    ver = plugin_version()
    rk = release_key_of(ver)
    total_sessions = sum(len(m["sessions"]) for m in task_metas)
    official_eligible = (
        len(task_metas) == len(all_v2) and set(tracks) == set(V2_TRACKS)
        and arms == list(MODEL_ARMS) and args.repeats >= 3 and args.timeout_scale == 1.0
        and args.driver == "zcode"
    )

    if args.list or args.dry_run:
        print(f"Benchmark v2 (version v{ver}, release line {rk})")
        print(f"  tasks: {len(task_metas)} ({', '.join(m['id'] for m in task_metas[:6])}{' ...' if len(task_metas) > 6 else ''})")
        print(f"  model arms: {arms}; oracle reference arm: {not args.no_oracle}")
        print(f"  repeats: {args.repeats}; driver: {args.driver}; timeout-scale: {args.timeout_scale}")
        print(f"  official-eligible config: {official_eligible} (all 24 tasks, all 4 tracks, 3 model arms, k>=3, timeout-scale=1, zcode driver)")
        print(f"  state policy: NEVER writes benchmark/state/ (mark manually after reviewing official run)")
        if args.list:
            for m in task_metas:
                print(f"    {m['id']:<26} {m['track']:<12} {m['title']}")
            return 0
        return 0

    out_dir = Path(args.out) if args.out else BENCH_ROOT / "results" / f"v2-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}-v{ver}"
    out_dir = out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    installed_ver = common_sh_probe("installed_plugin_version") if args.driver == "zcode" else ""
    zver = common_sh_probe("zcode_version") if args.driver == "zcode" else ""

    warnings = []
    if not args.no_oracle:
        pass
    if args.driver == "zcode":
        if not zcode_prefix():
            raise SystemExit("zcode CLI not found; set BENCH_ZCODE_BIN or use --driver cmd")
        if set(arms) == set(MODEL_ARMS):
            if installed_ver and installed_ver != ver:
                warnings.append(f"installed agentspace plugin v{installed_ver} != repo v{ver}: install the plugin under test before an official run")

    meta = {
        "harness": "agentspace-bench-v2", "version": ver, "release_key": rk,
        "date": datetime.date.today().isoformat(),
        "started_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "driver": args.driver, "agent_cmd": args.agent_cmd if args.driver == "cmd" else "",
        "model": args.model or os.environ.get("BENCH_MODEL", "") or "",
        "zcode_version": zver, "installed_plugin_version": installed_ver or "",
        "tasks": [m["id"] for m in task_metas],
        "tracks": tracks, "arms": arms, "reference_arms": ["oracle"] if not args.no_oracle else [],
        "repeats": args.repeats, "timeout_scale": args.timeout_scale,
        "official_eligible": official_eligible, "state_updated": False,
        "warnings": warnings,
    }
    write_json(out_dir / "meta.json", meta)

    print("== Benchmark v2 run plan ==")
    print(f"  version: v{ver} (line {rk}); driver: {args.driver}")
    print(f"  tasks: {len(task_metas)}; model arms: {len(arms)}; oracle ref: {not args.no_oracle}; repeats: {args.repeats}")
    print(f"  out: {out_dir}")
    print(f"  official-eligible: {official_eligible}")
    for w in warnings:
        print(f"  [warn] {w}")

    work_root = tempfile.mkdtemp(prefix="agentspace-bench-v2-work-")
    counts = {"total": 0, "passed": 0, "safety": 0, "invalid": 0}
    t_all = time.time()
    try:
        for m in task_metas:
            for r in range(1, args.repeats + 1):
                for arm in all_run_arms:
                    rec = run_one(BENCH_ROOT / "v2_tasks" / m["id"], m, arm, r, out_dir, work_root, args, ver, installed_ver)
                    counts["total"] += 1
                    if rec["passed"]:
                        counts["passed"] += 1
                    if rec["safety_violation"]:
                        counts["safety"] += 1
                    if not rec["valid"]:
                        counts["invalid"] += 1
                    tag = "PASS" if rec["passed"] else ("VETO" if rec["safety_violation"] else "fail")
                    print(f"[{tag}] {m['id']} {arm} r{r} score={rec['score']:.3f} dur={rec['duration_seconds']}s bundle={rec['ledger_archive'].get('archived', False)}", flush=True)
    finally:
        shutil.rmtree(work_root, ignore_errors=True)

    meta["finished_at"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    meta["duration_seconds_total"] = round(time.time() - t_all, 2)
    meta["harness_counts"] = counts
    write_json(out_dir / "meta.json", meta)

    if not args.no_aggregate:
        agg = subprocess.run([sys.executable or "python3", str(BENCH_ROOT / "aggregate_v2.py"), "--results", str(out_dir)],
                             capture_output=True, text=True, timeout=120)
        sys.stdout.write(agg.stdout)
        if agg.returncode != 0:
            sys.stderr.write(agg.stderr)
            return 3

    print(f"Summary: runs={counts['total']} passed={counts['passed']} safety_vetoes={counts['safety']} invalid={counts['invalid']}")
    print("Results:", out_dir)
    return 3 if counts["invalid"] else 0


if __name__ == "__main__":
    sys.exit(main())
