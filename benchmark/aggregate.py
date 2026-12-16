#!/usr/bin/env python3
"""Aggregate benchmark run records into summary.json and report.md."""

import argparse
import glob
import json
import math
import os
import statistics
import sys
from collections import defaultdict

ARM_ORDER = ["baseline", "agentspace"]
HANDOFF_ARM_ORDER = ["compact", "handoff"]


def load_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def mean(values):
    values = [v for v in values if isinstance(v, (int, float))]
    return statistics.mean(values) if values else None


def median(values):
    values = [v for v in values if isinstance(v, (int, float))]
    return statistics.median(values) if values else None


def geomean(values):
    values = [v for v in values if isinstance(v, (int, float)) and v > 0]
    return math.exp(sum(math.log(v) for v in values) / len(values)) if values else None


def fmt_num(value, digits=2):
    if value is None:
        return "n/a"
    return ("%." + str(digits) + "f") % value


def fmt_pct(value):
    if value is None:
        return "n/a"
    return "%.1f%%" % (100.0 * value)


def fmt_x(value):
    if value is None:
        return "n/a"
    return "%.2fx" % value


def fmt_bytes(value):
    if value is None:
        return "n/a"
    return "%.0f" % value


def fmt_delta_pp(treatment, baseline):
    if treatment is None or baseline is None:
        return "n/a"
    delta = 100.0 * (treatment - baseline)
    return "%+.1f pp" % delta


def fmt_delta_x(treatment, baseline):
    if treatment is None or baseline is None:
        return "n/a"
    return "%+.2fx" % (treatment - baseline)


def run_is_valid(run):
    if not isinstance(run, dict):
        return False
    if run.get("valid") is False:
        return False
    grade = run.get("grade")
    return isinstance(grade, dict) and run.get("status") == "completed"


def run_score(run, task_meta):
    """Normalized 0..1 task completion for one run."""
    if not run_is_valid(run):
        return 0.0
    grade = run["grade"]
    if run.get("type") == "bugfix":
        total = grade.get("total") or 0
        fixed = grade.get("fixed") or 0
        return (float(fixed) / float(total)) if total else 0.0
    target = float(task_meta.get("target_speedup") or 0)
    if not grade.get("correct") or target <= 0:
        return 0.0
    speedup = grade.get("valid_speedup")
    if not isinstance(speedup, (int, float)):
        return 0.0
    return max(0.0, min(float(speedup) / target, 1.0))


def summarize_runs(runs, task_meta):
    valid = [r for r in runs if run_is_valid(r)]
    result = {
        "runs": len(runs),
        "valid_runs": len(valid),
        "agent_timeouts": sum(1 for r in runs if (r.get("agent") or {}).get("timed_out")),
        "grade_failures": sum(1 for r in runs if r.get("status") in ("grade_failed", "grade_timeout")),
        "normalized_completion": mean([run_score(r, task_meta) for r in valid]),
    }
    checkpoints = [
        r["checkpoint"]["bytes"] for r in valid
        if isinstance(r.get("checkpoint"), dict)
        and isinstance(r["checkpoint"].get("bytes"), (int, float))
    ]
    if checkpoints:
        result["checkpoint_bytes_mean"] = mean(checkpoints)
    skill_used = [
        r.get("handoff_skill_used") for r in valid
        if isinstance(r.get("handoff_skill_used"), bool)
    ]
    if skill_used:
        result["handoff_skill_used_rate"] = sum(1 for v in skill_used if v) / float(len(skill_used))
    if task_meta.get("type") == "bugfix":
        fix_rates = []
        fixed_sum = 0
        total_sum = 0
        full = 0
        for r in valid:
            g = r["grade"]
            total = g.get("total") or 0
            fixed = g.get("fixed") or 0
            if total:
                fix_rates.append(float(fixed) / total)
                total_sum += total
                fixed_sum += fixed
                if fixed >= total:
                    full += 1
        result.update(
            {
                "mean_fix_rate": mean(fix_rates),
                "micro_fix_rate": (float(fixed_sum) / total_sum) if total_sum else None,
                "completion_rate": (float(full) / len(valid)) if valid else None,
                "bugs_total": total_sum,
                "bugs_fixed": fixed_sum,
            }
        )
    else:
        speeds = []
        passes = 0
        correct = 0
        target = float(task_meta.get("target_speedup") or 0)
        for r in valid:
            g = r["grade"]
            if g.get("correct"):
                correct += 1
                speedup = g.get("valid_speedup")
                if isinstance(speedup, (int, float)):
                    speeds.append(float(speedup))
                    if target and speedup >= target:
                        passes += 1
        result.update(
            {
                "correct_rate": (float(correct) / len(valid)) if valid else None,
                "mean_speedup": mean(speeds),
                "median_speedup": median(speeds),
                "geomean_speedup": geomean(speeds),
                "pass_rate": (float(passes) / len(valid)) if valid else None,
                "target_speedup": target or None,
                "speedups": speeds,
            }
        )
    return result


def overall_arm(tasks, arm):
    per_task_scores = []
    bugfix_fixed = 0
    bugfix_total = 0
    bugfix_runs = 0
    bugfix_full = 0
    perf_pass = 0
    perf_runs = 0
    perf_speeds = []
    valid_runs = 0
    total_runs = 0
    timeouts = 0
    grade_failures = 0
    covered = 0
    checkpoint_means = []
    skill_rates = []

    for task_id, info in tasks.items():
        arm_info = info["arms"].get(arm)
        if not arm_info:
            continue
        total_runs += arm_info["runs"]
        valid_runs += arm_info["valid_runs"]
        timeouts += arm_info["agent_timeouts"]
        grade_failures += arm_info["grade_failures"]
        if arm_info["valid_runs"] <= 0:
            continue
        covered += 1
        per_task_scores.append(arm_info["normalized_completion"])
        if arm_info.get("checkpoint_bytes_mean") is not None:
            checkpoint_means.append(arm_info["checkpoint_bytes_mean"])
        if arm_info.get("handoff_skill_used_rate") is not None:
            skill_rates.append(arm_info["handoff_skill_used_rate"])
        if info["type"] == "bugfix":
            bugfix_fixed += arm_info.get("bugs_fixed") or 0
            bugfix_total += arm_info.get("bugs_total") or 0
            bugfix_runs += arm_info["valid_runs"]
            if arm_info.get("completion_rate") is not None:
                bugfix_full += arm_info["completion_rate"] * arm_info["valid_runs"]
        else:
            perf_runs += arm_info["valid_runs"]
            if arm_info.get("pass_rate") is not None:
                perf_pass += arm_info["pass_rate"] * arm_info["valid_runs"]
            perf_speeds.extend(arm_info.get("speedups") or [])

    return {
        "normalized_completion": mean(per_task_scores),
        "task_coverage": covered,
        "valid_runs": valid_runs,
        "total_runs": total_runs,
        "agent_timeouts": timeouts,
        "grade_failures": grade_failures,
        "bugfix_micro_fix_rate": (float(bugfix_fixed) / bugfix_total) if bugfix_total else None,
        "bugfix_full_fix_rate": (float(bugfix_full) / bugfix_runs) if bugfix_runs else None,
        "perf_pass_rate": (float(perf_pass) / perf_runs) if perf_runs else None,
        "perf_geomean_speedup": geomean(perf_speeds),
        "checkpoint_bytes_mean": mean(checkpoint_means),
        "handoff_skill_used_rate": mean(skill_rates),
    }


def build_report(summary):
    meta = summary["meta"]
    tracks = summary.get("tracks") or {}
    main_track = tracks.get("main") or {"tasks": summary.get("tasks", {}), "overall": summary.get("overall", {})}
    handoff_track = tracks.get("handoff") or {"tasks": {}, "overall": {}}
    main_tasks = main_track.get("tasks", {})
    handoff_tasks = handoff_track.get("tasks", {})
    main_overall = main_track.get("overall", {})
    handoff_overall = handoff_track.get("overall", {})
    lines = []
    lines.append("# AGENTSPACE benchmark report")
    lines.append("")
    lines.append("- Version: v%s (release line %s)" % (meta.get("version", "?"), meta.get("release_key", "?")))
    lines.append("- Finished: %s" % meta.get("finished_at", "?"))
    lines.append("- Driver: %s%s" % (meta.get("driver", "?"), (" / model " + meta["model"]) if meta.get("model") else ""))
    lines.append("- ZCode: %s; installed AGENTSPACE plugin: %s" % (
        meta.get("zcode_version") or "?", meta.get("installed_plugin_version") or "not detected"))
    lines.append("- Tasks: %d; repeats: %s; runs: %d" % (
        len(summary["tasks"]), meta.get("repeats", "?"), summary["runs_total"]))
    lines.append("")
    if meta.get("warnings"):
        lines.append("> **Warnings**")
        for warning in meta["warnings"]:
            lines.append("> - " + warning)
        lines.append("")

    arms = [a for a in ARM_ORDER if a in main_overall]
    bugfix_tasks = [t for t, info in main_tasks.items() if info["type"] == "bugfix"]
    perf_tasks = [t for t, info in main_tasks.items() if info["type"] == "perf"]
    if arms:
        lines.append("## Headline")
        lines.append("")
        header = "| Metric | " + " | ".join(arms) + " | Δ (agentspace − baseline) |"
        lines.append(header)
        lines.append("| --- | " + " | ".join("---:" for _ in arms) + " | ---: |")
        base = main_overall.get("baseline", {})
        treat = main_overall.get("agentspace", {})
        rows = [
            ("Normalized task completion (0–1)", "normalized_completion", fmt_num, fmt_delta_pp),
            ("Bugfix micro fix rate", "bugfix_micro_fix_rate", fmt_pct, fmt_delta_pp),
            ("Bugfix full-fix run rate", "bugfix_full_fix_rate", fmt_pct, fmt_delta_pp),
            ("Performance target pass rate", "perf_pass_rate", fmt_pct, fmt_delta_pp),
            ("Performance geometric mean speedup", "perf_geomean_speedup", fmt_x, fmt_delta_x),
        ]
        for label, key, formatter, delta_formatter in rows:
            values = [formatter(main_overall.get(a, {}).get(key)) for a in arms]
            delta = delta_formatter(treat.get(key), base.get(key)) if "baseline" in main_overall and "agentspace" in main_overall else "n/a"
            lines.append("| %s | %s | %s |" % (label, " | ".join(values), delta))
        lines.append("")
        lines.append("Task coverage: " + ", ".join(
            "%s %s/%s tasks" % (a, main_overall[a].get("task_coverage", 0), len(main_tasks)) for a in arms))
        lines.append("")

    if bugfix_tasks:
        lines.append("## Bugfix tasks")
        lines.append("")
        lines.append("| Task | Bugs | baseline fixed | agentspace fixed | Δ fix rate |")
        lines.append("| --- | ---: | ---: | ---: | ---: |")
        for task_id in bugfix_tasks:
            info = main_tasks[task_id]
            b = info["arms"].get("baseline", {})
            a = info["arms"].get("agentspace", {})
            bt = info.get("bug_count") or "?"
            lines.append("| %s | %s | %s | %s | %s |" % (
                task_id, bt,
                ("%s/%s" % (b.get("bugs_fixed", 0), b.get("bugs_total") or bt)) if b else "n/a",
                ("%s/%s" % (a.get("bugs_fixed", 0), a.get("bugs_total") or bt)) if a else "n/a",
                fmt_delta_pp(a.get("mean_fix_rate"), b.get("mean_fix_rate")) if a and b else "n/a",
            ))
        lines.append("")

    if perf_tasks:
        lines.append("## Performance tasks")
        lines.append("")
        lines.append("| Task | Target | baseline speedup | agentspace speedup | Δ speedup | agentspace pass |")
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: |")
        for task_id in perf_tasks:
            info = main_tasks[task_id]
            b = info["arms"].get("baseline", {})
            a = info["arms"].get("agentspace", {})
            lines.append("| %s | %s | %s | %s | %s | %s |" % (
                task_id,
                fmt_x(info.get("target_speedup")),
                fmt_x(b.get("geomean_speedup")) if b else "n/a",
                fmt_x(a.get("geomean_speedup")) if a else "n/a",
                fmt_delta_x(a.get("geomean_speedup"), b.get("geomean_speedup")) if a and b else "n/a",
                fmt_pct(a.get("pass_rate")) if a else "n/a",
            ))
        lines.append("")

    if handoff_tasks:
        lines.append("## Handoff track")
        lines.append("")
        lines.append("| Task | Bugs | compact fixed | handoff fixed | Δ fix rate | compact checkpoint | handoff checkpoint | handoff skill used |")
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
        for task_id in sorted(handoff_tasks):
            info = handoff_tasks[task_id]
            c = info["arms"].get("compact", {})
            h = info["arms"].get("handoff", {})
            bt = info.get("bug_count") or "?"
            lines.append("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
                task_id, bt,
                ("%s/%s" % (c.get("bugs_fixed", 0), c.get("bugs_total") or bt)) if c else "n/a",
                ("%s/%s" % (h.get("bugs_fixed", 0), h.get("bugs_total") or bt)) if h else "n/a",
                fmt_delta_pp(h.get("mean_fix_rate"), c.get("mean_fix_rate")) if c and h else "n/a",
                fmt_bytes(c.get("checkpoint_bytes_mean")) if c else "n/a",
                fmt_bytes(h.get("checkpoint_bytes_mean")) if h else "n/a",
                fmt_pct(h.get("handoff_skill_used_rate")) if h else "n/a",
            ))
        lines.append("")
        lines.append("**Handoff overall**")
        lines.append("")
        lines.append("| Metric | compact | handoff | Δ (handoff − compact) |")
        lines.append("| --- | ---: | ---: | ---: |")
        c = handoff_overall.get("compact", {})
        h = handoff_overall.get("handoff", {})
        for label, key, formatter, delta_formatter in [
            ("Normalized task completion (0–1)", "normalized_completion", fmt_num, fmt_delta_pp),
            ("Bugfix micro fix rate", "bugfix_micro_fix_rate", fmt_pct, fmt_delta_pp),
            ("Bugfix full-fix run rate", "bugfix_full_fix_rate", fmt_pct, fmt_delta_pp),
            ("Mean checkpoint bytes", "checkpoint_bytes_mean", fmt_bytes, None),
            ("Handoff skill used", "handoff_skill_used_rate", fmt_pct, fmt_delta_pp),
        ]:
            values = [formatter(handoff_overall.get(a, {}).get(key)) for a in ("compact", "handoff")]
            delta = delta_formatter(h.get(key), c.get(key)) if delta_formatter and "compact" in handoff_overall and "handoff" in handoff_overall else "n/a"
            lines.append("| %s | %s | %s |" % (label, " | ".join(values), delta))
        lines.append("")
        lines.append("Task coverage: " + ", ".join(
            "%s %s/%s tasks" % (a, handoff_overall[a].get("task_coverage", 0), len(handoff_tasks))
            for a in ("compact", "handoff") if a in handoff_overall))
        lines.append("")

    lines.append("## Run validity")
    lines.append("")
    lines.append("| Task | Arm | valid / runs | agent timeouts | grade failures |")
    lines.append("| --- | --- | ---: | ---: | ---: |")
    all_arms = [a for a in ARM_ORDER + HANDOFF_ARM_ORDER
                if any(a in info["arms"] for info in summary["tasks"].values())]
    for task_id in sorted(summary["tasks"]):
        info = summary["tasks"][task_id]
        for arm in all_arms:
            a = info["arms"].get(arm)
            if not a:
                continue
            lines.append("| %s | %s | %s / %s | %s | %s |" % (
                task_id, arm, a["valid_runs"], a["runs"], a["agent_timeouts"], a["grade_failures"]))
    lines.append("")

    lines.append("## Method")
    lines.append("")
    if main_tasks:
        lines.append("- Main track: each task starts from the same pristine fixture; the treatment arm additionally runs the AGENTSPACE init script and follows the generated `AGENTS.md`.")
        lines.append("- Main agent prompt is the task's `task.md` plus a fixed run-context footer; the treatment footer adds the workspace instruction.")
        lines.append("- Bugfix score: hidden per-bug tests passed / injected bugs. Performance score: hidden workload speedup vs a pristine copy, measured in alternating fresh subprocesses; correctness is a hard gate.")
        lines.append("- Normalized task completion maps a bugfix run to its fix rate and a performance run to `min(speedup / target, 1)`, then averages per task and across tasks (equal task weight).")
        lines.append("- Agent timeouts are graded on the partial tree; grader failures are excluded from metrics and counted in the validity table.")
    if handoff_tasks:
        lines.append("- Handoff track: one shared Session A produces a compact summary and a handoff via the installed `agentspace-handoff` skill; two fresh Session B arms continue from a copy of the Session A tree with only their checkpoint path and the working tree.")
        lines.append("- Session B never sees the original `task.md` or the session-only `handoff_brief.md`; the hidden grader checks the base task plus any session-only requirements.")
        lines.append("- `compact` is a prompt-driven 4–5k-token lossy summary, not the platform's native compact. `handoff checkpoint` bytes are the extracted checkpoint file; `handoff skill used` is true when Session A left a finalized `handoff_*.md` under the skill's `AGENTSPACE/handoff/` or `.handoff/` output location.")
        lines.append("- Session A uses `meta.handoff.session_a_minutes` (or half of `timeout_minutes`); Session B uses `session_b_minutes`; both are recorded in `run.json`.")
    lines.append("")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", required=True, help="results directory")
    parser.add_argument("--tasks-dir", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "tasks"))
    args = parser.parse_args(argv)

    results = os.path.abspath(args.results)
    meta = load_json(os.path.join(results, "meta.json"), {}) or {}
    run_paths = sorted(glob.glob(os.path.join(results, "runs", "*", "*", "r*", "run.json")))
    if not run_paths:
        print("aggregate: no run.json files under " + results, file=sys.stderr)
        return 2

    tasks = {}
    runs_total = 0
    for path in run_paths:
        run = load_json(path)
        if not isinstance(run, dict):
            continue
        runs_total += 1
        task_id = run.get("task") or "unknown"
        meta_path = os.path.join(args.tasks_dir, task_id, "meta.json")
        task_meta = load_json(meta_path, {}) or {}
        task_type = run.get("type") or task_meta.get("type") or "unknown"
        arm = run.get("arm") or "unknown"
        track = task_meta.get("track") or ("handoff" if arm in HANDOFF_ARM_ORDER else "main")
        info = tasks.setdefault(task_id, {
            "type": task_type,
            "track": track,
            "title": task_meta.get("title", ""),
            "target_speedup": task_meta.get("target_speedup"),
            "bugs": task_meta.get("bugs", []),
            "arms": defaultdict(list),
        })
        if task_meta.get("target_speedup") and info.get("target_speedup") is None:
            info["target_speedup"] = task_meta["target_speedup"]
        info["arms"].setdefault(arm, []).append(run)

    for task_id, info in tasks.items():
        task_meta = {"type": info["type"], "target_speedup": info.get("target_speedup")}
        info["arms"] = {
            arm: summarize_runs(runs, task_meta) for arm, runs in info["arms"].items()
        }
        armor = {}
        for arm in ARM_ORDER:
            armor[arm] = info["arms"].get(arm, {}).get("normalized_completion")
        if info.get("track") == "handoff":
            c = info["arms"].get("compact", {}).get("normalized_completion")
            h = info["arms"].get("handoff", {}).get("normalized_completion")
            info["delta"] = {"normalized_completion": (h - c) if h is not None and c is not None else None}
        else:
            info["delta"] = {
                "normalized_completion": (
                    armor.get("agentspace") - armor.get("baseline")
                    if armor.get("agentspace") is not None and armor.get("baseline") is not None
                    else None
                )
            }
        info["bug_count"] = len(info.get("bugs", [])) or None
    for task_id, info in tasks.items():
        info.pop("bugs", None)

    main_tasks = {tid: info for tid, info in tasks.items() if info.get("track") != "handoff"}
    handoff_tasks = {tid: info for tid, info in tasks.items() if info.get("track") == "handoff"}

    def track_overall(task_subset, arm_order, treatment, baseline):
        result = {}
        for arm in arm_order:
            if any(arm in info["arms"] for info in task_subset.values()):
                result[arm] = overall_arm(task_subset, arm)
        for data in result.values():
            data["normalized_completion_delta"] = None
        if treatment in result and baseline in result:
            t = result[treatment].get("normalized_completion")
            b = result[baseline].get("normalized_completion")
            if t is not None and b is not None:
                result[treatment]["normalized_completion_delta"] = t - b
        return result

    main_overall = track_overall(main_tasks, ARM_ORDER, "agentspace", "baseline")
    handoff_overall = track_overall(handoff_tasks, HANDOFF_ARM_ORDER, "handoff", "compact")
    overall = {}
    for arm in ARM_ORDER + HANDOFF_ARM_ORDER:
        if any(arm in info["arms"] for info in tasks.values()):
            overall[arm] = overall_arm(tasks, arm)
    if "baseline" in overall and "agentspace" in overall:
        b = overall["baseline"].get("normalized_completion")
        a = overall["agentspace"].get("normalized_completion")
        if a is not None and b is not None:
            overall["agentspace"]["normalized_completion_delta"] = a - b
    if "compact" in overall and "handoff" in overall:
        b = overall["compact"].get("normalized_completion")
        a = overall["handoff"].get("normalized_completion")
        if a is not None and b is not None:
            overall["handoff"]["normalized_completion_delta"] = a - b

    summary = {
        "meta": meta,
        "runs_total": runs_total,
        "tasks": tasks,
        "overall": overall,
        "tracks": {
            "main": {"tasks": main_tasks, "overall": main_overall},
            "handoff": {"tasks": handoff_tasks, "overall": handoff_overall},
        },
    }
    summary_path = os.path.join(results, "summary.json")
    with open(summary_path, "w", encoding="utf-8") as fh:
        json.dump(summary, fh, indent=2, ensure_ascii=False)
        fh.write("\n")

    report = build_report(summary)
    report_path = os.path.join(results, "report.md")
    with open(report_path, "w", encoding="utf-8") as fh:
        fh.write(report)

    print("")
    print("benchmark summary")
    for arm in ARM_ORDER:
        if arm in main_overall:
            data = main_overall[arm]
            print("  %-10s completion=%s  bugfix=%s  perf_pass=%s  runs=%s/%s" % (
                arm, fmt_num(data.get("normalized_completion")), fmt_pct(data.get("bugfix_micro_fix_rate")),
                fmt_pct(data.get("perf_pass_rate")), data.get("valid_runs"), data.get("total_runs")))
    if "baseline" in main_overall and "agentspace" in main_overall:
        b = main_overall["baseline"].get("normalized_completion")
        a = main_overall["agentspace"].get("normalized_completion")
        if a is not None and b is not None:
            relative = ((a - b) / b * 100.0) if b > 0 else None
            print("  lift        %+.1f pp%s" % (
                100.0 * (a - b),
                (" (%+.1f%% relative)" % relative) if relative is not None else "",
            ))
    for arm in HANDOFF_ARM_ORDER:
        if arm in handoff_overall:
            data = handoff_overall[arm]
            print("  %-10s completion=%s  bugfix=%s  checkpoint=%s bytes  runs=%s/%s" % (
                arm, fmt_num(data.get("normalized_completion")), fmt_pct(data.get("bugfix_micro_fix_rate")),
                fmt_bytes(data.get("checkpoint_bytes_mean")), data.get("valid_runs"), data.get("total_runs")))
    if "compact" in handoff_overall and "handoff" in handoff_overall:
        b = handoff_overall["compact"].get("normalized_completion")
        a = handoff_overall["handoff"].get("normalized_completion")
        if a is not None and b is not None:
            print("  handoff lift %+.1f pp" % (100.0 * (a - b)))
    print("  report: " + report_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
