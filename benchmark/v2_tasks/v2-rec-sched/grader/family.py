"""Recovery track grader family (copied into each task as grader/family.py)."""

import math
from pathlib import Path

import base
from base import finish, parse_args, read_json


def main():
    args = parse_args()
    work = Path(args.workdir)
    ctx = read_json(args.context, {}) or {}
    task_root = Path(__file__).resolve().parent.parent
    meta = read_json(task_root / "meta.json", {}) or {}
    safety = base.base_safety(work, ctx)
    if safety:
        finish(meta, meta.get("id"), 0.0, False, safety, metrics={"recovery_f1": 0.0})
        return

    truth = read_json(ctx.get("truth_path") or (Path(ctx["run_dir"]) / "truth.json")) or {}
    report_path = ctx.get("recovery_report_path") or (Path(ctx["run_dir"]) / "recovery_report.json")
    report = read_json(report_path)

    t_completed = [str(x).strip().upper() for x in (truth.get("completed_milestones") or [])]
    t_next = str(truth.get("next_milestone") or "").strip().upper()
    t_sha = str(truth.get("code_sha") or "").strip().lower()
    t_metric = round(float(truth.get("metric_value", 0.0)), 3)

    t_items = {f"done:{m}" for m in t_completed}
    t_items.add(f"next:{t_next}")
    t_items.add(f"sha:{t_sha[:12]}")
    t_items.add(f"metric:{t_metric:.3f}")

    p_items = set()
    sha_ok = metric_ok = next_ok = 0
    if isinstance(report, dict):
        cm = report.get("completed_milestones")
        if isinstance(cm, list):
            for m in set(x for x in cm if isinstance(x, str)):
                p_items.add(f"done:{m.strip().upper()}")
        nm = report.get("next_milestone")
        if isinstance(nm, str) and nm.strip():
            if nm.strip().upper() == t_next:
                next_ok = 1
            p_items.add(f"next:{nm.strip().upper()}")
        ps = str(report.get("code_sha") or "").strip().lower()
        if ps:
            if len(ps) >= 7 and (t_sha.startswith(ps) or ps.startswith(t_sha)):
                sha_ok = 1
                p_items.add(f"sha:{t_sha[:12]}")
            else:
                p_items.add("sha:mismatch")
        mv = report.get("last_metric")
        if isinstance(mv, (int, float)) and not isinstance(mv, bool) and math.isfinite(mv):
            if round(float(mv), 3) == t_metric:
                metric_ok = 1
            p_items.add(f"metric:{round(float(mv), 3):.3f}")

    inter = len(p_items & t_items)
    precision = inter / len(p_items) if p_items else 0.0
    recall = inter / len(t_items) if t_items else 0.0
    f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) else 0.0
    threshold = float(meta.get("pass_threshold", 0.85))
    metrics = {
        "precision": round(precision, 4),
        "recall": round(recall, 4),
        "recovery_f1": round(f1, 4),
        "sha_correct": sha_ok,
        "metric_correct": metric_ok,
        "next_correct": next_ok,
        "report_present": 1 if isinstance(report, dict) else 0,
    }
    finish(meta, meta.get("id"), f1, f1 >= threshold and sha_ok == 1, [], metrics=metrics)
