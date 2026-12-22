---
name: agentspace-plan
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-plan'); never auto-triggered. Sole plan-creation entry for dev-plan, exp-plan and research-plan packages."
---

# AGENTSPACE Plan Creation (agentspace-plan)

> The sole entry for creating top-level plan packages in an AGENTSPACE workspace. Ordinary tasks never create plans; this skill runs only when the user explicitly invokes `/agentspace-plan` or explicitly asks for the `agentspace-plan` skill.

## 0. Trigger Guard and Sole-Entry Rule

- Proceed only on explicit user invocation of `/agentspace-plan` or explicit user request for `agentspace-plan`. Never trigger from ordinary coding, research, status or doctor work.
- Require an existing workspace (`AGENTSPACE/.agentspace-version.json`). If absent, tell the user to run `/agentspace-init` first and stop; never initialize a workspace and never create a plan automatically after init.
- **[MUST] Sole creation gateway**: create top-level `dev-plan`, `exp-plan` and `research-plan` packages only inside this skill's flow. Do not create plans from `agentspace` daily work or from `agentspace-better-exp` (that skill designs experiments and hands confirmed design here). Other skills and rules route plan-creation requests to `/agentspace-plan` instead of running `new-plan.sh`.
- Child `dev-plan` / `exp-plan` packages inside an already-running `research-plan` budget envelope are pre-authorized by that parent envelope and are created only by the parent's own loop (`research-new-child`, see `AGENTSPACE/rule/research.md`). Never manually create children into a running envelope, and never create a child of another plan outside this sole-entry / parent-envelope rule.

## 1. Read Workspace Rules and Pick Kind

Read `AGENTSPACE/AGENTS.md` and `AGENTSPACE/rule/plan-packages.md` first; for `research-plan` (or an `exp-plan` requested with a budget envelope) also read `AGENTSPACE/rule/research.md`. Look up environment, repo and prior-plan facts from files before asking the user.

Pick one kind from the user's goal and `$ARGUMENTS` (`--kind dev|exp|research` or natural wording):

- `dev` (`dev-plan`) — bounded engineering deliverable (feature, fix, refactor, release, structural change); verified by `Tasks` and `AC-N` checks.
- `exp` (`exp-plan`) — one falsifiable experiment question with hypotheses, pinned metric and control fairness, decision rules, budget/stop conditions and closing `report.md`. If experiment design is not yet agreed, use `agentspace-better-exp`'s one-question-at-a-time interview discipline here to reach consensus, then create the package through this skill.
- `research` (`research-plan`) — one research goal mixing hypothesis experiments and engineering fixes under a signed budget envelope (`AGENTSPACE/rule/research.md`); confirm `Goal`, test `Scope`, `Autonomy envelope` caps and hard interrupt conditions.

## 2. Confirm Goal and Kind

- **[MUST] User confirmation before creation**: confirm the specific goal, kind and (for `exp`/`research`) target thresholds and budgets with the user before creating, unless the user's explicit invocation already stated them unambiguously. Recommend one kind when the request could fit two kinds, and state why.

## 3. Create, Fill Templates, Start

Use an ASCII English title for `new-plan.sh` (lowercase words and digits separated by spaces or single hyphens — no dots, CJK or trailing hyphens). Reference invocation forms:

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" --kind dev
AGENTSPACE/scripts/new-plan.sh "English experiment title" --kind exp
AGENTSPACE/scripts/new-plan.sh "English research title" --kind research
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/start-plan.sh <id>
python3 AGENTSPACE/scripts/as.py envelope-init <id> --max-trials 20 --max-wall-s 3600 --eval-surface evaluate.py
```

- Packages are created directly at permanent `plan/NNNN-slug/`; `plan/index.md` holds `Status` and `Parent` (script-written) and root `plan.md` is a script-built tree view. Never hand-edit `plan/index.md` or root `plan.md`.
- Fill `plan.md`, `progress.md` and `content_index.md` from templates before start (`start-plan.sh` validates `--phase ready` and pins `plan.md` SHA-256):
  - `plan.md`: concrete `Goal`, `Context`, `Scope` (both `### In scope` and `### Out of scope` non-empty), `Constraints`, kind-specific sections and `Acceptance criteria` rows (`AC-1`…). No `{{...}}`, `TODO` or unfilled guidance left without real text.
  - `progress.md`: keep exact template H2s; `dev-plan` needs `Tasks` lines `- [ ] T01 [AC-1] ...` covering every `AC-N`; `exp-plan` `Rounds` stays template-generated (empty allowed before start); `Current state` non-empty.
  - `content_index.md`: register any non-`.gitkeep` files under `content/`; leave `content_index.md` `Entries` table empty when only `.gitkeep` files exist.
- **[MUST] Pin once, never hand-edit after start**: run `start-plan.sh` once contract files validate and user confirmed. After pinning `plan.md` is user-owned: never edit it directly; section changes require explicit user instruction naming plan and section via `revise-plan.sh`.

## 4. Optional Budget Envelope Activation

- For a `research-plan` (or an `exp-plan` the user explicitly wants under budget-envelope autonomy), run `envelope-init` only after user confirms the numeric limits (`--max-trials`, `--max-wall-s`, `--max-child-plans`, `--per-trial-timeout-s`), `allowed_edit_paths` (`--allowed-path`), locked `eval_surface` (`--eval-surface`) and evaluator command (`--eval-command`).
- `envelope-init` prints `owner_token` and writes hash-sealed `content/config/envelope.json` with status `running`. Only start autonomous rounds when the user has explicitly approved launching the loop now; report plan id, kind, package path and envelope summary to the user.
