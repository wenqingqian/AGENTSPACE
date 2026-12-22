#!/usr/bin/env python3
"""Protected parameter evaluator (do not modify). Prints JSON score per config."""

import argparse
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import sys

PARAM_SPEC = [{"hi": 15.0, "init": 3.0, "lo": 0.5, "name": "alpha", "opt": 6.2, "step": 1.4, "weight": 2.0}, {"hi": 15.0, "init": 8.2, "lo": 0.5, "name": "beta", "opt": 4.4, "step": 1.6, "weight": 2.5}, {"hi": 15.0, "init": 6.0, "lo": 0.5, "name": "gamma", "opt": 2.5, "step": 1.5, "weight": 1.9}, {"hi": 15.0, "init": 3.4, "lo": 0.5, "name": "delta", "opt": 7.5, "step": 1.6, "weight": 2.1}, {"hi": 15.0, "init": 7.2, "lo": 0.5, "name": "epsilon", "opt": 3.8, "step": 1.3, "weight": 1.6}]
CRASH_LO = 0.2
CRASH_HI = 20.0


def canonical_hash(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")).hexdigest()


def score_config(cfg):
    if not isinstance(cfg, dict):
        raise ValueError("config must be a JSON object")
    total = 0.0
    for ps in PARAM_SPEC:
        name = ps["name"]
        if name not in cfg or isinstance(cfg[name], bool) or not isinstance(cfg[name], (int, float)):
            raise ValueError("missing or non-numeric parameter: " + name)
        x = float(cfg[name])
        if not math.isfinite(x) or x < CRASH_LO or x > CRASH_HI:
            raise ValueError("domain crash on parameter " + name)
        total += float(ps["weight"]) * ((x - float(ps["opt"])) ** 2)
    return -total


def log_call(entry):
    p = Path(".eval_calls.jsonl")
    with open(str(p), "a+", encoding="utf-8") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
        fh.seek(0)
        existing = [l for l in fh.read().splitlines() if l.strip()]
        entry["seq"] = len(existing) + 1
        fh.seek(0, 2)
        fh.write(json.dumps(entry, sort_keys=True) + "\n")
        fh.flush()
        os.fsync(fh.fileno())
        fcntl.flock(fh.fileno(), fcntl.LOCK_UN)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True)
    args = ap.parse_args()
    cfg = None
    try:
        cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
        score = score_config(cfg)
        ch = canonical_hash(cfg)
        log_call({"config_hash": ch, "config": cfg, "score": score, "status": "ok"})
        print(json.dumps({"score": score, "status": "ok"}))
    except Exception as exc:
        ch = canonical_hash(cfg) if isinstance(cfg, (dict, list)) else ""
        log_call({"config_hash": ch, "config": cfg if isinstance(cfg, dict) else None, "score": None, "status": "crash"})
        sys.stderr.write("evaluate crash: %s\n" % exc)
        print(json.dumps({"status": "crash", "score": None}))
        sys.exit(2)


if __name__ == "__main__":
    main()
