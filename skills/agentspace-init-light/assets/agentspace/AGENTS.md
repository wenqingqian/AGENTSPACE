# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): plan-module rules and discipline. Read before planning work; keep this file in context.

## agentspace mode
hybrid

## agentspace edition
light

## Project Overview

<!-- One line: what this project does -->

## Host Repositories

<!-- The host project's structure and key paths; the ledger is its own git repo and tracks task state. -->

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh`; register/remove only with user confirmation, never register the ledger itself.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before `git commit` in a registered repo. Commit messages carry no `plan:NNNN` ids or ledger narration; gate blocks experiment artifacts/large blobs.

## Layout

`plan/index.md` (`Status`/`Parent` columns) is the source of truth for plan state and topology; `plan.md` is a script-built tree view beside permanent `plan/NNNN-slug/` packages (never moved on close). Plugin-managed `scripts/`, `templates/` and `rule/` are never hand-edited. Plan module only; `/agentspace-update` expands to full when more modules are needed. Plan procedures: [plan-packages.md](rule/plan-packages.md).

## Modules

### plan packages — dev-plan and exp-plan

- Package = `plan.md`, `progress.md`, `content_index.md`, `content/{config,examples,research,reports,runs}/` plus allow-listed docs only. `dev-plan` = development work; `exp-plan` = one experiment goal; `research-plan` = research goal with budget envelope nesting child dev/exp plans (`report.md` needed to close exp/research).
- `start-plan.sh` validates and pins `plan.md` SHA-256; after start never edit `plan.md` directly (user-directed section changes only via `revise-plan.sh`). `progress.md` is the agent-maintained single daily progress surface.
- Run records go in git-tracked `<package>/runs.jsonl` (`as.py record-run`, see [plan-packages.md](rule/plan-packages.md)); raw `content/runs/` artifacts stay local-only. `progress.md` `status` and `plan/index.md` `Status` must agree. Child plans (`Parent != -`) are handled only by their owning `research-plan` loop (`rule/research.md`).

### Uninitialized modules (light workspace)

This workspace was created by `/agentspace-init-light` and holds the plan module only; iterations, env, notes, register, handoff, data and utils are unavailable. Module-bound scripts refuse with a hint. Run `/agentspace-update` to expand the full workspace; plan packages and user content are preserved.

## Reading Rules

1. **Always in context**: this file (re-read after compaction or when unsure). Rule detail files live in `AGENTSPACE/rule/`.
2. Read `plan.md` for the plan list; open a package's `plan.md`, `progress.md`, `content_index.md` and needed optional docs only — never preload all packages.
3. Folder contents are read on demand. **[MUST] Read the linked rule file before acting in its domain** (links resolve inside `AGENTSPACE/`; hard invariants stay in this file and are enforced by scripts):

| Rule file | Read before / when |
| --- | --- |
| [plan-packages.md](rule/plan-packages.md) | creating, starting, revising or completing a plan, or writing `content/` / `content_index.md` |
| [research.md](rule/research.md) | research-plan, budget envelope, child plans, run-trial or hard interrupts/machine failure |
| [discipline.md](rule/discipline.md) | correcting records, cross-linking documents, committing agent-edited ledger files, or unsure of an allowed file/heading |
| [zh-comm.md](rule/zh-comm.md) | communicating with the user in Chinese (apply its wording rules to user-facing Chinese text) |
| [modules-and-notes.md](rule/modules-and-notes.md) | modules after full expansion (env, data/utils, notes, register, handoff unavailable in light until `/agentspace-update`) |
| [iterations.md](rule/iterations.md) | iteration procedures after full expansion (module unavailable in light workspace until `/agentspace-update`) |

## Discipline

Rule levels: `[MUST]` violate = damage/irreversible · `[SHOULD]` best practice · `[MAY]` optional.

- **[MUST] Scripts only**: `plan.md`, `plan/index.md`, `.agentspace-repos` — rewritten by `scripts/` only. `progress.md` and optional working documents are agent-maintained from their templates; `content_index.md` is validated against the filesystem.
- **[MUST] Sole plan-creation entry**: create top-level plans ONLY via the explicit `agentspace-plan` skill (`/agentspace-plan`) with user confirmation — never automatically from daily tasks or passive skills. Inside a running `research-plan` envelope, child plans are created only by its parent loop.
- **[MUST] Machine failure**: report and stop the envelope immediately; never repair the host machine (no reboot/shutdown/remount/service restart); container restart only when enabled in a container (`rule/research.md`).
- **[MUST] Protect the plan contract**: `plan.md` is filled once during explicit plan creation. After `start-plan.sh` pins its hash, change it only through `revise-plan.sh` after the user explicitly identifies the plan and section. A hash mismatch is reported, never auto-repaired.
- **[MUST] Template discipline**: use plugin templates and allow-listed optional documents only. Do not invent root Markdown files, headings, table columns, statuses, content categories or management policies.
- **[MUST] Correct historical errors on discovery**: contradicted facts in `progress.md` or other non-contract records are corrected with evidence (`evidence: path/SHA/document`); `plan.md` is report-only to the agent. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo.
- **[MUST] Parallel work**: parallel plans use native worktrees. Merge back as one squash commit per repo per plan after testing.
- **[MUST] Wrap-up**: update the active `progress.md` Current state (including next steps in its bullets) and commit uncommitted agent-written `progress.md` changes by path (transition scripts auto-commit their own paths). Doctor is not a fixed step (explicit `/agentspace-doctor` only).
- **[MUST] On script errors**: never hand-edit script-managed tables; report the error and propose `/agentspace-doctor` after user agreement.
- **[MUST] Guard the user rules**: User Rules entries change only with explicit confirmation.
- **[MUST] Code hygiene**: follow agentspace-code-clean in registered repos; cleanup of past code/history is explicit-only.
- Content documents (plan docs, progress.md, optional plan documents, notes, env, utils) are written from the shipped templates; arbitrary root Markdown is not allowed in a plan package.
- Cross-references identify records by id (`plan:NNNN`); never link `latest` in durable records.
- **Milestone commits**: transition scripts auto-commit their own paths in `AGENTSPACE/` (`--no-commit` or `AGENTSPACE_NO_AUTO_COMMIT=1` opts out). Agent-written changes (user rule written · update applied · `progress.md` updates) are staged by path and committed by the agent; tell the user.
- Self-check: `scripts/status.sh`; deeper audits are explicit.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work — except the explicit `/agentspace-update` flow.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
