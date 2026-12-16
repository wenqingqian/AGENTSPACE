#!/usr/bin/env python3
"""Compose one benchmark run record from the artifacts on disk.

The shell runner owns process orchestration; this helper turns its artifacts
(agent result, grader outcome, diff, prompt) into a stable run.json that the
aggregator can consume.
"""

import argparse
import hashlib
import json
import os
import sys
import time


def read_json(path):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return None


def parse_json_object(path):
    """Read the grader's stdout; tolerate log lines around the JSON object."""
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read().strip()
    except OSError:
        return None
    if not text:
        return None
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        for line in reversed(text.splitlines()):
            line = line.strip()
            if not line.startswith("{"):
                continue
            try:
                return json.loads(line)
            except json.JSONDecodeError:
                continue
    return None


def sha256_file(path):
    try:
        digest = hashlib.sha256()
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()
    except OSError:
        return ""


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True)
    parser.add_argument("--task", required=True)
    parser.add_argument("--type", required=True)
    parser.add_argument("--arm", required=True)
    parser.add_argument("--repeat", type=int, required=True)
    parser.add_argument("--status", required=True)
    parser.add_argument("--agent-result", required=True)
    parser.add_argument("--grade-result")
    parser.add_argument("--grade-stdout")
    parser.add_argument("--git-diff")
    parser.add_argument("--base-sha", default="")
    parser.add_argument("--prompt")
    parser.add_argument("--started-at", default="")
    parser.add_argument("--finished-at", default="")
    parser.add_argument("--version", default="")
    parser.add_argument("--plugin-version", default="")
    parser.add_argument("--warnings", default="", help="one warning per line")
    parser.add_argument("--checkpoint", default="", help="checkpoint file for a handoff-track arm")
    parser.add_argument("--session-a-result", default="", help="Session A result JSON for a handoff-track arm")
    parser.add_argument("--handoff-skill-used", default="", help="1 when Session A produced the handoff via the skill")
    args = parser.parse_args(argv)

    agent = read_json(args.agent_result) or {
        "exit_code": None,
        "timed_out": False,
        "duration_seconds": None,
        "error": "agent result missing",
    }
    grader = read_json(args.grade_result) if args.grade_result else None
    grade = parse_json_object(args.grade_stdout) if args.grade_stdout else None

    checkpoint = None
    if args.checkpoint:
        checkpoint = {"path": os.path.basename(args.checkpoint), "bytes": 0, "sha256": ""}
        if os.path.exists(args.checkpoint):
            checkpoint["bytes"] = os.path.getsize(args.checkpoint)
            checkpoint["sha256"] = sha256_file(args.checkpoint)
        else:
            checkpoint["missing"] = True

    session_a = None
    if args.session_a_result:
        sa = read_json(args.session_a_result)
        if isinstance(sa, dict):
            session_a = {
                "exit_code": sa.get("exit_code"),
                "timed_out": bool(sa.get("timed_out")),
                "duration_seconds": sa.get("duration_seconds"),
                "error": sa.get("error", ""),
            }

    handoff_skill_used = None
    if args.handoff_skill_used != "":
        handoff_skill_used = args.handoff_skill_used.lower() in ("1", "true", "yes")

    diff_path = args.git_diff or ""
    diff_bytes = 0
    if diff_path and os.path.exists(diff_path):
        diff_bytes = os.path.getsize(diff_path)

    record = {
        "task": args.task,
        "type": args.type,
        "arm": args.arm,
        "repeat": args.repeat,
        "status": args.status,
        "valid": args.status == "completed" and isinstance(grade, dict),
        "started_at": args.started_at,
        "finished_at": args.finished_at or time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "agent": {
            "exit_code": agent.get("exit_code"),
            "timed_out": bool(agent.get("timed_out")),
            "duration_seconds": agent.get("duration_seconds"),
            "error": agent.get("error", ""),
        },
        "grader": {
            "exit_code": (grader or {}).get("exit_code"),
            "timed_out": bool((grader or {}).get("timed_out")),
            "duration_seconds": (grader or {}).get("duration_seconds"),
            "error": (grader or {}).get("error", ""),
        },
        "grade": grade,
        "git": {
            "base_sha": args.base_sha,
            "diff_bytes": diff_bytes,
            "diff_sha256": sha256_file(diff_path) if diff_path else "",
        },
        "prompt_sha256": sha256_file(args.prompt) if args.prompt else "",
        "version": args.version,
        "installed_plugin_version": args.plugin_version,
        "warnings": [w for w in args.warnings.splitlines() if w.strip()],
        "checkpoint": checkpoint,
        "session_a": session_a,
        "handoff_skill_used": handoff_skill_used,
    }

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    tmp = args.out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(record, fh, indent=2, ensure_ascii=False)
        fh.write("\n")
    os.replace(tmp, args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
