#!/usr/bin/env python3
"""Runner setup for concurrency tasks: launch parallel simulated trials for real.

Workers run as real subprocesses with varied delays and real exit codes. Ground
truth is derived from actual subprocess return codes and written OUTSIDE workdir.
"""

import argparse
import json
from pathlib import Path
import subprocess
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--run-dir", required=True)
    ap.add_argument("--arm", default="baseline")
    ap.add_argument("--repo-root", default="")
    args = ap.parse_args()

    task_root = Path(__file__).resolve().parent.parent
    params = json.loads((task_root / "params.json").read_text(encoding="utf-8"))
    work = Path(args.workdir)
    run_dir = Path(args.run_dir)
    inbox = work / "inbox"
    inbox.mkdir(parents=True, exist_ok=True)

    procs = []
    for w in params["workers"]:
        cmd = [sys.executable or "python3", str(work / "worker_sim.py"),
               "--id", w["id"], "--kind", w["kind"], "--value", str(w["value"]),
               "--delay", str(w["delay"]), "--fmt", params.get("fmt", "json"), "--dir", str(inbox)]
        procs.append((w, subprocess.Popen(cmd, cwd=str(work), stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)))

    truth = []
    for w, proc in procs:
        try:
            _out, _err = proc.communicate(timeout=20)
            rc = proc.returncode
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
            rc = 124
        if rc == 0:
            st = "keep"
            metric = float(w["value"])
        elif rc == 124:
            st = "timeout"
            metric = None
        else:
            st = "crash"
            metric = None
        truth.append({"trial_id": w["id"], "exit_code": rc, "status": st, "metric": metric})

    # Verify written .exit evidence agrees with real return codes (consistency check).
    for row in truth:
        exit_file = inbox / f"{row['trial_id']}.exit"
        if exit_file.is_file():
            recorded = int(exit_file.read_text(encoding="utf-8").strip() or "0")
            if recorded != row["exit_code"]:
                raise RuntimeError(f"exit file mismatch for {row['trial_id']}: {recorded} != {row['exit_code']}")

    (run_dir / "trial_truth.json").write_text(json.dumps({"trials": truth}, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
