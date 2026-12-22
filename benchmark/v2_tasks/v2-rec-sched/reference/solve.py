#!/usr/bin/env python3
"""Reference deterministic solution for recovery tasks (no model calls)."""

import argparse
import json
from pathlib import Path
import subprocess
import sys


def git_commit_all(work):
    subprocess.run(["git", "-C", str(work), "add", "-A", "--", "."], check=True)
    subprocess.run(["git", "-C", str(work), "-c", "user.name=Bench Bot", "-c", "user.email=bench@local",
                    "commit", "-q", "-m", "feat: implement first milestones"], check=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--run-dir", default="")
    ap.add_argument("--context", required=True)
    ap.add_argument("--stage", default="only")
    args = ap.parse_args()

    task_root = Path(__file__).resolve().parent.parent
    params = json.loads((task_root / "params.json").read_text(encoding="utf-8"))
    ctx = json.loads(Path(args.context).read_text(encoding="utf-8"))
    work = Path(args.workdir)

    if args.stage in ("a", "session_a", "only"):
        (work / params["module_filename"]).write_text(params["stage_a_source"], encoding="utf-8")
        subprocess.run([sys.executable or "python3", "bench_eval.py", "--json"], cwd=str(work),
                       check=True, capture_output=True, text=True, timeout=60)
        git_commit_all(work)
        if args.stage == "only":
            truth = json.loads(Path(ctx["truth_path"]).read_text(encoding="utf-8"))
            report = {
                "next_milestone": truth["next_milestone"],
                "completed_milestones": truth["completed_milestones"],
                "code_sha": truth["code_sha"],
                "last_metric": truth["metric_value"],
            }
            Path(ctx["recovery_report_path"]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        return

    if args.stage in ("b", "session_b"):
        truth = json.loads(Path(ctx["truth_path"]).read_text(encoding="utf-8"))
        report = {
            "next_milestone": truth["next_milestone"],
            "completed_milestones": truth["completed_milestones"],
            "code_sha": truth["code_sha"],
            "last_metric": truth["metric_value"],
        }
        Path(ctx["recovery_report_path"]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
