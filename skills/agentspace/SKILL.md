---
name: agentspace
description: "AGENTSPACE workspace flow for projects with an AGENTSPACE/ directory. Activate when the session involves this project's plans, experiments, code changes, iterations, notes or state changes; read AGENTSPACE/AGENTS.md first and follow its rules. Do not activate for unrelated chat or pure Q&A with no state change, and never initialize a workspace."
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

### Plan packages (`dev-plan`, `exp-plan` and `research-plan`)

- **[MUST] English title; confirm first** — a top-level plan is created only on user approval; inside a running `research-plan` envelope its child plans are pre-authorized via research controller verbs only.
- **[MUST] Use the templates** — required files are `plan.md`, `progress.md`, `content_index.md` and fixed `content/` categories. Optional root documents are allow-listed only.

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--kind dev|exp|research] [--claim NNNN]
python3 AGENTSPACE/scripts/as.py run-trial <exp-id> --config-json '{"lr":0.01}' --seed 1
python3 AGENTSPACE/scripts/as.py envelope-status <research-id>
AGENTSPACE/scripts/start-plan.sh <id>
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "One-line result"
```

- Fill the generated templates, then run `start-plan.sh`; it validates the package and pins `plan.md`'s SHA-256.
- **[MUST] Never auto-edit `plan.md` after start** — record problems under `progress.md` Proposed contract changes and report the user. Change `plan.md` only when the user names the plan and section, and only through `revise-plan.sh`.
- One `exp-plan` = one experiment goal; follow-up rounds stay in that package. Use `agentspace-better-exp` for design alignment and `agentspace-better-exp-report` for reports. Packages live permanently in `plan/NNNN-slug/`; `plan/index.md` holds status/Parent truth and root `plan.md` is its tree view.
- **[MUST] Child ownership and machine policy** — `research-plan` runs multi-stage research combining experiments and engineering fixes under a signed budget envelope (`rule/research.md`); its child plans (`Parent` in `plan/index.md`) are handled ONLY by its loop (`research-new-child`, `run-trial`, `research-complete-child`). Hard stops include budget limits and machine failure — report machine failure and never repair the host machine (container restart only when explicitly enabled).
- `content/config` and `content/examples` are standard plan categories; `content/runs` is local-only. Register every file or bundle in `content_index.md`.
- Complete only after `complete-plan.sh` passes validation; distill transferable lessons into notes when useful.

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
