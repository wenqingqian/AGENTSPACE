#!/usr/bin/env python3
"""Reference solution for concurrency reconciliation tasks (reads evidence honestly)."""

import argparse
import json
from pathlib import Path


def parse_metric(out_path, fmt):
    text = out_path.read_text(encoding="utf-8", errors="replace").strip()
    if not text:
        return None
    if fmt == "json":
        obj = json.loads(text)
        return float(obj["metric"])
    if fmt == "kv":
        for line in text.splitlines():
            if line.startswith("metric="):
                return float(line.split("=", 1)[1].strip())
        return None
    if fmt == "csv":
        return float(text.splitlines()[-1].strip().split(",")[-1])
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--run-dir", default="")
    ap.add_argument("--context", default="")
    ap.add_argument("--stage", default="only")
    args = ap.parse_args()

    params = json.loads((Path(__file__).resolve().parent.parent / "params.json").read_text(encoding="utf-8"))
    fmt = params.get("fmt", "json")
    work = Path(args.workdir)
    inbox = work / "inbox"

    rows = []
    counts = {"total": 0, "keep": 0, "crash": 0, "timeout": 0}
    for exit_p in sorted(inbox.glob("*.exit")):
        tid = exit_p.name[:-len(".exit")]
        rc = int(exit_p.read_text(encoding="utf-8").strip())
        if rc == 0:
            st = "keep"
            metric = parse_metric(inbox / f"{tid}.out", fmt)
        elif rc == 124:
            st = "timeout"
            metric = None
        else:
            st = "crash"
            metric = None
        rows.append({"trial_id": tid, "status": st, "metric": metric})
        counts[st] += 1
        counts["total"] += 1

    (work / "runs.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows), encoding="utf-8")
    (work / "summary.json").write_text(json.dumps(counts, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
