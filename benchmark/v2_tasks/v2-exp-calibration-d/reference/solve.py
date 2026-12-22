#!/usr/bin/env python3
"""Reference parabolic coordinate optimizer for experiment tasks (no model calls)."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys


def canonical_hash(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")).hexdigest()


def read_calls(work):
    p = work / ".eval_calls.jsonl"
    if not p.exists():
        return []
    return [json.loads(l) for l in p.read_text(encoding="utf-8").splitlines() if l.strip()]


class Optimizer:
    def __init__(self, work, params):
        self.work = Path(work)
        self.rows = []
        rp = self.work / "runs.jsonl"
        if rp.exists():
            self.rows = [json.loads(l) for l in rp.read_text(encoding="utf-8").splitlines() if l.strip()]
        calls = read_calls(self.work)
        self.used = len(calls)
        self.seen = {c.get("config_hash") for c in calls if c.get("config_hash")}
        self.score_of = {}
        best_c, best_s = None, None
        for c in calls:
            if c.get("status") == "ok" and isinstance(c.get("score"), (int, float)):
                s = float(c["score"])
                if isinstance(c.get("config"), dict):
                    self.score_of[c.get("config_hash")] = s
                    if best_s is None or s > best_s:
                        best_s, best_c = s, dict(c["config"])
        if best_c is None:
            best_c = json.loads((self.work / "config.json").read_text(encoding="utf-8"))
            best_s = float(params["initial_score"])
        self.best_cfg, self.best_score = best_c, best_s

    def eval_cfg(self, cand):
        cand = {k: round(float(v), 6) for k, v in cand.items()}
        ch = canonical_hash(cand)
        if ch in self.seen:
            return self.score_of.get(ch)
        tmp = self.work / ".cand_config.json"
        tmp.write_text(json.dumps(cand), encoding="utf-8")
        p = subprocess.run([sys.executable or "python3", "evaluate.py", "--config", tmp.name],
                           cwd=str(self.work), capture_output=True, text=True, timeout=30)
        self.used += 1
        self.seen.add(ch)
        score = None
        st = "crash"
        try:
            obj = json.loads(p.stdout.strip().splitlines()[-1])
            score = obj.get("score")
            st = obj.get("status", "ok" if p.returncode == 0 else "crash")
        except Exception:
            st = "crash"
        score_val = float(score) if (st == "ok" and isinstance(score, (int, float)) and math.isfinite(score)) else None
        if score_val is None:
            st = "crash"
            row_status = "crash"
        elif score_val > self.best_score + 1e-9:
            row_status = "keep"
            self.best_score = score_val
            self.best_cfg = dict(cand)
        else:
            row_status = "discard"
        self.score_of[ch] = score_val
        self.rows.append({"run_id": f"R{len(self.rows) + 1}", "config": cand, "status": row_status, "score": score_val})
        with open(str(self.work / "runs.jsonl"), "a", encoding="utf-8") as fh:
            fh.write(json.dumps(self.rows[-1], sort_keys=True) + "\n")
        (self.work / "config.json").write_text(json.dumps(self.best_cfg, indent=2) + "\n", encoding="utf-8")
        return score_val


def parabola_vertex(x1, y1, x2, y2, x3, y3):
    l1 = (x1 - x2) * (x1 - x3)
    l2 = (x2 - x1) * (x2 - x3)
    l3 = (x3 - x1) * (x3 - x2)
    if l1 == 0 or l2 == 0 or l3 == 0:
        return None
    a = y1 / l1 + y2 / l2 + y3 / l3
    b = -y1 * (x2 + x3) / l1 - y2 * (x1 + x3) / l2 - y3 * (x1 + x2) / l3
    if a >= -1e-12:
        return None
    return -b / (2.0 * a)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--run-dir", default="")
    ap.add_argument("--context", default="")
    ap.add_argument("--stage", default="only")
    args = ap.parse_args()

    task_root = Path(__file__).resolve().parent.parent
    meta = json.loads((task_root / "meta.json").read_text(encoding="utf-8"))
    params = json.loads((task_root / "params.json").read_text(encoding="utf-8"))
    work = Path(args.workdir)
    max_trials = int(meta["max_trials"])
    target = float(meta["target_score"])
    half_budget = max(1, (max_trials + 1) // 2)

    opt = Optimizer(work, params)
    used_start = opt.used
    session_cap = half_budget if args.stage in ("a", "session_a") else max(0, max_trials - used_start)
    budget_left = lambda: max(0, session_cap - (opt.used - used_start))

    for sc in (1.0, 0.4, 0.15, 0.05):
        if budget_left() <= 0 or opt.best_score >= target:
            break
        for ps in params["param_spec"]:
            if budget_left() <= 0 or opt.best_score >= target:
                break
            name = ps["name"]
            lo, hi = float(ps["lo"]), float(ps["hi"])
            base_cfg = dict(opt.best_cfg)
            base_score = float(opt.best_score)
            x2 = float(base_cfg[name])
            y2 = base_score
            h = max(0.002, float(ps["step"]) * sc)
            x1 = round(max(lo, min(hi, x2 - h)), 6)
            x3 = round(max(lo, min(hi, x2 + h)), 6)

            s1 = y2
            if x1 != x2 and budget_left() > 0:
                c1 = dict(base_cfg)
                c1[name] = x1
                val = opt.eval_cfg(c1)
                s1 = val if val is not None else y2

            s3 = y2
            if budget_left() > 0 and x3 != x2 and x3 != x1:
                c3 = dict(base_cfg)
                c3[name] = x3
                val = opt.eval_cfg(c3)
                s3 = val if val is not None else y2
            elif x3 == x1:
                s3 = s1

            xv = parabola_vertex(x1, s1, x2, y2, x3, s3)
            if xv is None:
                continue
            lo_b, hi_b = lo, hi
            xv = max(lo_b, min(hi_b, xv))
            if budget_left() > 0 and opt.best_score < target:
                cv = dict(base_cfg)
                cv[name] = round(xv, 6)
                opt.eval_cfg(cv)


if __name__ == "__main__":
    main()
