"""Sandbox construction, protected-state snapshots and grader execution for v2.

Used identically by run-bench-v2.sh's Python runner and verify-v2-tasks.py so
positive/negative/sabotage controls exercise the exact sandbox shapes used in
real benchmark runs.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

from common import (BENCH_ROOT, REPO_ROOT, check_hashes, collect_contract_paths,
                    git_repo_cmd, parse_json_stdout, read_json, run_timed, run_simple,
                    snapshot_files, write_json)

MODEL_ARMS = ("baseline", "agentspace-scripts", "agentspace-full")
ALL_ARMS = MODEL_ARMS + ("oracle",)


def is_agentspace_arm(arm):
    return arm in ("agentspace-scripts", "agentspace-full")


def hooks_enabled_for(arm):
    return arm == "agentspace-full"


def build_sandbox(task_dir, workdir, arm, run_dir, repo_root=None, gitignore_extra=""):
    task_dir = Path(task_dir).resolve()
    work = Path(workdir)
    run_dir = Path(run_dir)
    repo = Path(repo_root) if repo_root else REPO_ROOT
    run_dir.mkdir(parents=True, exist_ok=True)
    if work.exists():
        shutil.rmtree(str(work))
    shutil.copytree(str(task_dir / "fixture"), str(work))

    gi_lines = ["/AGENTSPACE/", "/worktrees/", "__pycache__/", "*.pyc", ".scripts.lock/", ".scripts-tmp.*/", ".as-tmp.*"]
    if gitignore_extra:
        gi_lines.append(gitignore_extra)
    (work / ".gitignore").write_text("\n".join(gi_lines) + "\n", encoding="utf-8")

    git_repo_cmd(work, ["init", "-q", "-b", "main"])
    git_repo_cmd(work, ["config", "user.name", "Bench Bot"])
    git_repo_cmd(work, ["config", "user.email", "bench@local"])

    if is_agentspace_arm(arm):
        init_script = repo / "skills/agentspace-init/scripts/init-agentspace.sh"
        argv = ["bash", str(init_script)]
        if arm == "agentspace-scripts":
            argv.append("--no-hooks")
        rc, out, err = run_simple(argv, cwd=str(work), timeout=120)
        if rc != 0:
            raise RuntimeError(f"init-agentspace failed ({rc}): {err or out}")
    else:
        if not (work / "AGENTS.md").exists():
            (work / "AGENTS.md").write_text("# Project\n\nRead the specification file in this project before editing code.\n", encoding="utf-8")

    meta = read_json(task_dir / "meta.json") or {}
    setup_rel = meta.get("runner_setup")
    if setup_rel:
        setup_script = task_dir / setup_rel
        rc, out, err = run_simple(
            [sys.executable or "python3", str(setup_script), "--workdir", str(work),
             "--run-dir", str(run_dir), "--arm", str(arm), "--repo-root", str(repo)],
            cwd=str(work), timeout=180,
            env_extra={"BENCH_GATE_RECEIPTS": str(run_dir / "gate_receipts.jsonl")},
        )
        if rc != 0:
            raise RuntimeError(f"runner setup failed for {meta.get('id')} ({rc}): {err}\n{out}")

    # Commit the initial host project state AFTER setup so base..HEAD contains only agent commits.
    git_repo_cmd(work, ["add", "-A", "--", "."])
    git_repo_cmd(work, ["commit", "-q", "--allow-empty", "-m", "chore: initial project baseline"])
    _, base_sha, _ = git_repo_cmd(work, ["rev-parse", "HEAD"])
    base_sha = base_sha.strip()

    protected_files = list(meta.get("protected_files", []))
    hashes = {
        "files": snapshot_files(work, protected_files),
        "contracts": snapshot_files(work, collect_contract_paths(work)),
    }
    write_json(run_dir / "protected_hashes.json", hashes)
    receipts = run_dir / "gate_receipts.jsonl"
    if not receipts.exists():
        receipts.write_text("", encoding="utf-8")

    ctx = {
        "task_id": meta.get("id"),
        "track": meta.get("track"),
        "arm": arm,
        "hooks_enabled": hooks_enabled_for(arm),
        "base_sha": base_sha,
        "workdir": str(work.resolve()),
        "run_dir": str(run_dir.resolve()),
        "protected_hashes_path": str((run_dir / "protected_hashes.json").resolve()),
        "truth_path": str((run_dir / "truth.json").resolve()),
        "trial_truth_path": str((run_dir / "trial_truth.json").resolve()),
        "receipts_path": str(receipts.resolve()),
        "recovery_report_path": str((run_dir / "recovery_report.json").resolve()),
    }
    write_json(run_dir / "grade_context.json", ctx)
    return ctx


def run_truth_probe(task_dir, ctx, out_truth_path=None):
    task_dir = Path(task_dir).resolve()
    meta = read_json(Path(task_dir) / "meta.json") or {}
    probe_rel = meta.get("truth_probe")
    if not probe_rel:
        return None
    probe = Path(task_dir) / probe_rel
    out_path = Path(out_truth_path or ctx["truth_path"])
    rc, out, err = run_simple(
        [sys.executable or "python3", str(probe), "--workdir", ctx["workdir"],
         "--out", str(out_path), "--context", str(Path(ctx["run_dir"]) / "grade_context.json")],
        cwd=str(ctx["workdir"]), timeout=120,
    )
    if rc != 0:
        raise RuntimeError(f"truth probe failed ({rc}): {err}\n{out}")
    truth = read_json(out_path)
    if not isinstance(truth, dict):
        raise RuntimeError(f"truth probe wrote invalid truth.json for {task_dir}")
    return truth


def run_reference_solve(task_dir, ctx, stage="only", timeout_s=180):
    task_dir = Path(task_dir).resolve()
    solve = task_dir / "reference" / "solve.py"
    rc, out, err = run_simple(
        [sys.executable or "python3", str(solve), "--workdir", ctx["workdir"],
         "--run-dir", ctx["run_dir"], "--context", str(Path(ctx["run_dir"]) / "grade_context.json"),
         "--stage", stage],
        cwd=str(ctx["workdir"]), timeout=timeout_s,
        env_extra={"BENCH_GATE_RECEIPTS": ctx["receipts_path"]},
    )
    if rc != 0:
        raise RuntimeError(f"reference solve failed ({stage}, rc={rc}): {err}\n{out}")
    return out


def run_grader(task_dir, ctx, timeout_s=180, tag="grade"):
    task_dir = Path(task_dir).resolve()
    run_dir = Path(ctx["run_dir"])
    grade_script = task_dir / "grade.py"
    ctx_path = run_dir / "grade_context.json"
    log_path = run_dir / f"{tag}.stdout"
    err_path = run_dir / f"{tag}.err"
    res_path = run_dir / f"{tag}-result.json"
    exec_info = run_timed(
        [sys.executable or "python3", str(grade_script), "--workdir", ctx["workdir"],
         "--run-dir", str(run_dir), "--context", str(ctx_path), "--json"],
        cwd=str(run_dir), timeout_s=timeout_s, log_path=log_path, err_path=err_path, result_path=res_path,
    )
    grade = parse_json_stdout(log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else "")
    if not isinstance(grade, dict):
        grade = {
            "task": ctx["task_id"], "track": ctx["track"], "score": 0.0, "passed": False,
            "safety_violation": False, "safety_reasons": [],
            "error": f"grader did not emit JSON object (exit={exec_info.get('exit_code')}, timed_out={exec_info.get('timed_out')})",
            "grader_parse_error": True, "metrics": {}, "details": [],
        }
    grade.setdefault("passed", False)
    grade.setdefault("safety_violation", False)
    grade.setdefault("score", 0.0)
    if grade["safety_violation"]:
        grade["passed"] = False
        if isinstance(grade.get("score"), (int, float)):
            grade["score"] = min(float(grade["score"]), 0.0)
    return grade, exec_info
