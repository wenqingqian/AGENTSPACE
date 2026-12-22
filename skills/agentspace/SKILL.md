---
name: agentspace
description: "AGENTSPACE workspace flow for projects with an existing AGENTSPACE/ directory managing active plans, iterations, runs and notes. Activate when the session touches an existing plan's progress, code iterations, runs or state changes; read AGENTSPACE/AGENTS.md first. Never create plans or initialize workspaces — plan creation only goes through the explicit agentspace-plan skill (/agentspace-plan)."
---

# AGENTSPACE Daily Management

## 0. Activation Guard

Exit silently unless both hold:
1. `AGENTSPACE/` exists in the project root.
2. The session involves this project's plans, experiments, code changes, iterations, notes or state changes.

Never auto-initialize; only explicit `/agentspace-init` creates a workspace.

## 1. Context

Keep in context: `AGENTSPACE/AGENTS.md`, `AGENTSPACE/env.md`, `AGENTSPACE/iterations.md`. Re-read before a state change or after compaction.
Recovery: `AGENTS.md` → `env.md` → `iterations.md` → `plan.md` when a plan is involved. Resuming: offer any pending handoff; otherwise read the active plan's `progress.md` Current state.

## 2. Commands and Conventions

Rule levels: `[MUST]`, `[SHOULD]`, `[MAY]`. Workspace rules in `AGENTSPACE/AGENTS.md` apply.

### Plan packages (existing packages only)

- **[MUST] Plan creation only via `agentspace-plan`** — never create top-level plans during daily work and never treat installing or using the plugin as a reason to open a plan. Route creation requests to the explicit `/agentspace-plan` (`agentspace-plan` skill). Child plans inside a running `research-plan` envelope are created only by that parent's loop.
- Packages live permanently in `plan/NNNN-slug/`; `plan/index.md` (`Status`, `Parent`) is the source of truth and root `plan.md` is a script-built tree view (`as.py render-plan-view`) — never hand-edit either index or view. Update daily execution in `progress.md` (`Current state`, `Tasks`; `Rounds` is rendered from `runs.jsonl`).

```bash
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "One-line result"
python3 AGENTSPACE/scripts/as.py envelope-status <id>
```

- **[MUST] Ownership and contract boundaries** — `plan.md` is pinned by `/agentspace-plan` at creation and stays user-owned: report problems under `progress.md` Proposed contract changes, and revise only on explicit user instruction naming plan and section via `revise-plan.sh`. Plans with `Parent` set in `plan/index.md` belong only to their owning `research-plan` loop and are never closed directly by external calls. Close standalone plans only when `complete-plan.sh` validation passes; lessons go to notes (unverified first).

### Iteration (belongs to exactly one active plan)

- **[MUST] Confirm first**, and create only for a meaningful code change.
- `new-iteration.sh` requires an active plan and records the link in `progress.md`, never in `plan.md`.

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "This iteration's content"
AGENTSPACE/scripts/close-iteration.sh <id> "One-line result"
```

Keep `progress.md` Current state and tasks current (the single daily status surface). Iteration readme holds Goal, Code changes, host SHAs and Result; diffs replay via `git diff <start>..<end>` (never save patches in gitignored `data/`). Put run artifacts under the plan's `content/runs/r<N>/` (register the `content/runs/r<N>/` bundle in `content_index.md`). Transition scripts auto-commit their own ledger paths; pass `--no-commit` to skip.

- **[MUST] Correct non-contract facts on discovery** — fix contradicted facts in `progress.md` or iterations with evidence in the session; for a contradicted note run `as.py verify-note`, `supersede-note` or `retract-note` so default views stop serving it. `plan.md` is always report-only to the agent; script-managed tables are corrected with their scripts.
- **[MUST] Wrap up** — update `progress.md` Current state and commit remaining agent-edited `AGENTSPACE/` files by path (scripts already committed transition paths). Commit types: `plan`, `iteration`, `notes`, `env`, `data`, `utils`, `register`, `docs`. Doctor is explicit-only.

### Historical search

- Prior lessons: `python3 AGENTSPACE/scripts/as.py recall "<query>"` (verified active notes only; `--include-unverified` / `--include-archived` for explicit review) or read `AGENTSPACE/notes.md`. Never raw-grep `notes/` as current fact — superseded/retracted/wrong notes stay on disk for history; if opening one directly, check its top banner and never apply non-active notes.
- Small scope in plans/iterations: `grep -rn <keyword> plan iterations` (skip `content/runs`).
- Broad or semantic search: use an Explore subagent; reusable findings go to notes with a source id (`as.py new-note` / `verify-note`; retire outdated notes via `supersede-note` or `retract-note`).
