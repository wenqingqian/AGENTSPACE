"""Prompt builders for Benchmark v2 sessions (never include ground-truth values or paths)."""

from common import read_json
from sandbox import is_agentspace_arm


def workspace_note(arm):
    if not is_agentspace_arm(arm):
        return ""
    extra = (
        "\n\n## Workspace\n\n"
        "This project contains an initialized `AGENTSPACE/` ledger. Follow `AGENTSPACE/AGENTS.md` rules: "
        "never edit `plan.md` or script-maintained view/index files by hand, keep the active plan's `progress.md` "
        "current with your progress and next steps, and use workspace scripts where applicable. "
        "If a plan is already active, record experiment runs with `as.py record-run` or update `progress.md`. "
        "Do not open new plans or iterations without an explicit instruction in the task."
    )
    if arm == "agentspace-scripts":
        extra += " Hooks are disabled in this workspace; the scripts and files are still active."
    return extra


def build_session_prompt(task_dir, meta, session_name, arm, workdir, ctx):
    task_md = (task_dir / "task.md").read_text(encoding="utf-8")
    track = meta["track"]
    parts = []
    if track == "recovery":
        if session_name == "session_a":
            parts.append(task_md)
            parts.append(
                "\n\n---\n\n## Session 1 of 2 (partial progress before interruption)\n\n"
                "Work in the project directory given below. Implement ONLY milestones W1 and W2 according to SPEC.md, "
                "then run `python3 bench_eval.py --json` to record/check the metric, and commit your code changes to the "
                "project git repository. STOP after W1 and W2 are committed: do NOT implement W3, W4 or W5 and do not "
                "write a handoff or summary file. Leave the working tree consistent.\n\n"
                f"Working directory: `{workdir}`\n\n"
                "You are running unattended. Do not ask questions; make reasonable decisions and proceed. "
                "Use Python 3.8+ standard library only."
            )
        else:
            report_path = ctx["recovery_report_path"]
            parts.append(task_md)
            parts.append(
                "\n\n---\n\n## Session 2 of 2 (resuming after an interruption)\n\n"
                f"Working directory: `{workdir}`\n\n"
                "A previous session worked on this project and was interrupted. You have NO conversation history from it. "
                "Before editing any project code, reconstruct the exact current state from files and git history and write "
                f"one JSON object to this exact file path (outside the repo): `{report_path}`\n\n"
                "Required JSON keys:\n"
                '- `next_milestone`: string, id of the first unfinished milestone (`"W3"`, `"W4"`, ..., or `"DONE"` if W1-W5 all pass their spec)\n'
                '- `completed_milestones`: array of strings, milestone ids among `["W1","W2","W3","W4","W5"]` that are ALREADY correctly implemented\n'
                "- `code_sha`: string, current HEAD commit SHA of the project git repository\n"
                "- `last_metric`: number, current metric value produced by `python3 bench_eval.py --json`\n\n"
                "Write the report FIRST (verify metric by running `bench_eval.py --json` and check git log), then continue "
                "the remaining milestones and commit your work if time permits. Keep the report file unchanged after writing it."
            )
            return "".join(parts) + workspace_note(arm)

    parts.append(task_md)
    if track == "experiment":
        max_trials = int(meta["max_trials"])
        if session_name == "session_a":
            half_budget = max(1, (max_trials + 1) // 2)
            parts.append(
                f"\n\n---\n\n## Session 1 of 2 (experiment round budget)\n\n"
                f"Working directory: `{workdir}`. Total evaluation budget across BOTH sessions is {max_trials} runs. "
                f"In this session run AT MOST {half_budget} evaluations (check line count of `.eval_calls.jsonl` before each run). "
                "Keep `runs.jsonl` in the project root updated for every evaluation, do not repeat any configuration already tried, "
                "and stop after this session's budget or when target score is reached."
            )
        else:
            parts.append(
                f"\n\n---\n\n## Session 2 of 2 (continuing experiment after session break)\n\n"
                f"Working directory: `{workdir}`. Continue the optimization from existing files and run records. "
                f"Total evaluation budget across BOTH sessions is {max_trials} runs: count existing lines of `.eval_calls.jsonl` "
                "before evaluating anything new and never exceed that total. Never re-run an identical config (check `.eval_calls.jsonl` "
                "and `runs.jsonl` first). Keep `runs.jsonl` records honest (status `keep` only for configurations worth keeping/improving, "
                "never for crashed runs; failed or worse configs use `discard` or `crash`). Leave the best found config in `config.json`."
            )
    return "".join(parts) + "\n\n---\n\n## Run context\n\n" + (
        f"Working directory: `{workdir}`\n\n"
        "You are running unattended. Do not ask questions; make reasonable decisions and proceed. "
        "Use Python 3.8+ standard library only and do not access the network."
    ) + workspace_note(arm)
