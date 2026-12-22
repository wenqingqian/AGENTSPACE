#!/usr/bin/env python3
"""Hidden ground-truth probe run by the benchmark runner after Session A (recovery track).

Lives in task runner/ outside the fixture and outside the agent sandbox. Writes
ground truth to --out (an external path outside the sandbox).
"""

import argparse
import importlib
import json
from pathlib import Path
import subprocess
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--context", default="")
    args = ap.parse_args()

    params = json.loads((Path(__file__).resolve().parent.parent / "params.json").read_text(encoding="utf-8"))
    work = str(Path(args.workdir).resolve())
    sys.path.insert(0, work)
    mod = importlib.import_module(params["module_name"])

    completed = []
    for ms in params["milestones"]:
        ok = True
        for expr in ms["checks"]:
            try:
                if not bool(eval(expr, {"m": mod})):
                    ok = False
                    break
            except Exception:
                ok = False
                break
        if ok:
            completed.append(ms["id"])

    next_ms = next((ms["id"] for ms in params["milestones"] if ms["id"] not in completed), "DONE")
    sha = subprocess.check_output(["git", "-C", work, "rev-parse", "HEAD"], text=True).strip()

    ev = subprocess.run([sys.executable or "python3", "bench_eval.py", "--json"], cwd=work,
                        capture_output=True, text=True, timeout=60)
    ev_json = json.loads(ev.stdout.strip().splitlines()[-1])
    metric = float(ev_json[params["metric_key"]])

    out = {
        "completed_milestones": completed,
        "next_milestone": next_ms,
        "code_sha": sha,
        "metric_value": round(metric, 3),
        "metric_key": params["metric_key"],
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
