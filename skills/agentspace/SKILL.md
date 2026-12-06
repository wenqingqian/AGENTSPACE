---
name: agentspace
description: "AGENTSPACE workspace flow for projects that already have an AGENTSPACE/ directory. Activate when the session involves this project's experiments, plan/iteration work, code changes, experiment records, notes or state queries; read AGENTSPACE/AGENTS.md first and follow its rules. Do not activate for unrelated chat or pure Q&A with no state change, and never initialize a workspace (that is the explicit /agentspace-init command)."
---

# AGENTSPACE Daily Management

## 0. Activation Guard

Check in order; if any condition fails, exit silently (do not mention this skill, handle as a normal request):
1. `AGENTSPACE/` directory exists in project root
2. The session involves this project's **experiments / code changes / iteration / state changes**

Never auto-initialize AGENTSPACE — only the explicit `/agentspace-init` can.

## 1. Context

Keep the content of these files in context; when unsure (e.g. after a compaction) or **before any state change**, re-read them: `AGENTSPACE/AGENTS.md` (module rules and discipline), `AGENTSPACE/env.md` (environment), `AGENTSPACE/iterations.md` (iteration status).

Recovery sequence (session start / uncertain state): `AGENTS.md` → `env.md` → `iterations.md` → `plan.md` (task-related) → `exp.md` (experiments enrolled). Resuming a session: if `handoff/index.md` lists a pending handoff, offer to consume the newest one (never auto-consume — the handoff skill is explicit-only); otherwise read "Current state · next steps" in `iterations/latest/readme.md`.

## 2. Commands and Conventions

Rule levels: `[MUST]` = violation causes damage or is irreversible — always follow; `[SHOULD]` = best practice; `[MAY]` = optional. Module rules, the commit gate, scripts-only, wrap-up and cross-references live in `AGENTSPACE/AGENTS.md` and are not repeated here.

### Plan (one task may span several plans)

- **[MUST] English titles only** — plan titles become filenames.
- **[MUST] Confirm with the user first** — describe what the plan covers; create it only on approval.
- **[MUST] Bounded work only** — a plan is for a feature, a bug fix, a refactor, an experiment, a structural change; never for a quick check, a search, a read or an answer.

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--base NNNN] [--claim NNNN]   # Outputs plan:NNNN; --base links a direction anchor; --claim atomically reserves a specific id (parallel lanes)
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "One-line result"   # after the plan document's "Result" section is filled — the script refuses a placeholder
```
- Create: run `new-plan.sh`, then fill `plan/todo/NNNN-*.md` (goal / background / steps). Direction anchors: the agentspace-base-plan skill.
- Complete (SHOULD, after the run): review the plan's iterations and distill transferable lessons into notes (`templates/note.md`, source `plan:NNNN`).

### Iteration (belongs to exactly one plan)

- **[MUST] Confirm with the user first**, and only for a meaningful code change — a feature step, a refactor, a change with experiment validation; simple edits get none.
- A plan spans several commits and a commit may span several iterations: there is no 1:1 mapping.

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "This iteration's content"   # Outputs iteration_NNNN
AGENTSPACE/scripts/close-iteration.sh <id> "One-line result"   # after the readme's "Result" section is written
```
In the readme — keep "Current state · next steps" and "Log" current while working:
- "Code changes (diff)": one `- File: path/to/file` line per touched file; for a code change also save `git -C <host> diff <start>..<end> > data/diff-<start>..<end>.patch` and register it.
- Runs: one row per run in the readme's Run log table (parameters / config / result / run dir) with artifacts under `iteration_NNNN/data/runs/r<N>/`. Experiment output not tied to a run also goes to `iteration_NNNN/data/` (gitignored).
- After closing (SHOULD): transferable lessons become a note (`templates/note.md`, source `iteration_NNNN`) that back-links this readme.

### Experiment → the agentspace-exp skill

**[MUST]** Experiment records go through the agentspace-exp skill only — the explicit `/agentspace-exp` command, or its one-time offer that the user accepts. One exp = one goal: follow-up rounds fold into the open exp, never a new exp per round. A closed goal is reopened before the next round. Routine correctness-verification runs are not enrolled unless the user confirms. The lifecycle scripts are the execution mechanism of this flow, not a substitute for it: enrollment/design alignment comes first.

**[MUST] Correct historical errors on discovery** — if a record contradicts verified current facts (code/commit, `env.md`, current tables), fix or delete the wrong statement in this session and append `- <date> corrected: … (evidence: …)` to its Log/Related section (or a `> correction: …` line); then milestone-commit. For a script-maintained Summary/Result cell use `scripts/revise-iteration.sh` — never hand-edit `iterations.md` or `iterations/index.md`. Three tiers: an active `plan/base/` file is report-only; plan facts/bookkeeping are evidence-correctable; plan goals/direction/acceptance and user rules need user confirmation. No closing gate.

### Historical Search (results / which plan touched file Y)

- Small scope: `grep -rn <keyword> plan iterations notes` (exclude `data/`).
- Synonyms, descriptive wording or a large scope: delegate to a subagent (Explore) to read the "Code changes (diff)" / "Result" sections and summarize.
- A reusable finding goes to notes, with its source id.

## 3. Milestone Commits

Triggers are listed in AGENTS.md (Discipline). Stage the paths of the change, never the whole ledger:
```bash
git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"
```
Types: `plan` / `iteration` / `exp` / `notes` / `env` / `data` / `utils` / `register` / `docs`. Report the commit to the user. Only the AGENTSPACE repository is ever committed by this workflow; host code state is recorded by commit SHA, the diff against host HEAD saved to `data/` when needed. Deeper audits: the explicit `/agentspace-doctor` command (`--minor` | `--major [--fix]`) — never triggered automatically.
