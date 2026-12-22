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

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`).
- **Confirmation**: registering or removing a repo needs explicit user confirmation; the ledger itself is never registered.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only after exit 0.
- **Messages**: no bookkeeping id (`plan:NNNN`) and no ledger narration in a code commit.
- **Files**: the gate blocks experiment artifacts and large blobs and warns on data files. On a block: unstage, move data to a safe local location and offer a `.gitignore` line.
- **Standalone mode**: registered repos are the work object, exempt from whitelist semantics.

## Layout

`plan.md` is the script-maintained entry view beside `plan/`. Each plan is a package directory under `plan/todo/NNNN-slug/` or `plan/done/NNNN-slug/`. The ledger also holds plugin-managed `templates/` and `scripts/`, plus `.agentspace-*` files. A light workspace has the plan module only; `/agentspace-update` expands the full workspace when other modules are needed.

## Modules

### plan packages — dev-plan and exp-plan

- One task = one or more plans; numeric ids increase globally and are never reused. A package contains required `plan.md`, `progress.md`, `content_index.md` and `content/{config,examples,research,reports,runs}/`. Optional root documents are limited to `design.md`, `research.md`, `report.md`, and script-owned `revisions.md`.
- `dev-plan` covers features, fixes, refactors, releases and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds. An `exp-plan` requires `report.md` before completion.
- Scripts:
  ```bash
  AGENTSPACE/scripts/new-plan.sh "English title" [--kind dev|exp] [--claim NNNN]
  AGENTSPACE/scripts/start-plan.sh <id>
  AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
  AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
  AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result"
  ```
- Author the initial templates. `start-plan.sh` validates and pins the SHA-256 of `plan.md` in `plan/index.md`. After activation the agent never edits `plan.md` directly; an explicit user instruction naming the plan and section is applied only through `revise-plan.sh`, which records the change in `revisions.md`.
- `progress.md` is the agent-maintained execution document. Contract problems go under `Proposed contract changes` and are reported to the user; `plan.md` stays unchanged.
- `content/` root holds directories only. Fixed categories are `config`, `examples`, `research`, `reports`, `runs`; `content_index.md` registers every logical file or bundle. `runs/` is local-only and gitignored (`content/runs/r<N>/` per run).
- `plan/todo/` and `plan/done/` position, `progress.md` status, `plan.md` view rows and `plan/index.md` must agree. Only scripts edit `plan.md` and `plan/index.md`; `scripts/plan-check.py` validates the package.

### Uninitialized modules (light workspace)

This workspace was created by `/agentspace-init-light` and holds the plan module only; iterations, env, notes, register, handoff, data and utils are unavailable. Module-bound scripts refuse with a hint. Run `/agentspace-update` to expand the full workspace; plan packages and user content are preserved.

## Reading Rules

1. **Always in context**: this file. Lost or unsure after compaction → re-read.
2. Read `plan.md` for the plan list; open a package's `plan.md`, `progress.md`, `content_index.md` and only the optional documents the task needs. Never preload all packages.
3. Folder contents are read on demand.

## Discipline

Rule levels: `[MUST]` violate = damage/irreversible · `[SHOULD]` best practice · `[MAY]` optional.

- **[MUST] Scripts only**: `plan.md`, `plan/index.md`, `.agentspace-repos` — rewritten by `scripts/` only. `progress.md` and optional working documents are agent-maintained from their templates; `content_index.md` is validated against the filesystem.
- **[MUST] Confirm before creating**: a plan is created only with explicit user confirmation; simple changes get none. An `exp-plan` is proposed only for a meaningful experiment goal the user confirms.
- **[MUST] Protect the plan contract**: `plan.md` is filled once during explicit plan creation. After `start-plan.sh` pins its hash, change it only through `revise-plan.sh` after the user explicitly identifies the plan and section. A hash mismatch is reported, never auto-repaired.
- **[MUST] Template discipline**: use plugin templates and allow-listed optional documents only. Do not invent root Markdown files, headings, table columns, statuses, content categories or management policies.
- **[MUST] Correct historical errors on discovery**: contradicted facts in `progress.md` or other non-contract records are corrected with evidence (`evidence: path/SHA/document`); `plan.md` is report-only to the agent. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo.
- **[MUST] Parallel work**: parallel plans default to native worktrees; the deprecated agentspace-parallel skill is explicit-use only. Merge back as one squash commit per repo per plan after testing.
- **[MUST] Wrap-up**: update the active `progress.md` Current state (including next steps in its bullets) and commit uncommitted agent-written `progress.md` changes by path (transition scripts auto-commit their own paths). Doctor is not a fixed step: deeper audits are explicit (`/agentspace-doctor`).
- **[MUST] On script errors**: never hand-edit script-managed tables; report the error and propose `/agentspace-doctor` after user agreement.
- **[MUST] Guard the user rules**: User Rules entries change only with explicit confirmation.
- **[MUST] Code hygiene**: follow agentspace-code-clean in registered repos; cleanup of past code/history is explicit-only.
- Content documents (plan docs, progress.md, optional plan documents, notes, env, utils) are written from the shipped templates; arbitrary root Markdown is not allowed in a plan package.
- Cross-references identify records by id (`plan:NNNN`); never link `latest` in durable records.
- **Milestone commits**: transition scripts (plan new/start/revise/complete, add-plan-doc, register-module, optional-module) auto-commit only their own paths in `AGENTSPACE/` (`--no-commit` or `AGENTSPACE_NO_AUTO_COMMIT=1` opts out and prints the command). Agent-written changes (user rule written · update applied · `progress.md` updates) are staged by path and committed by the agent; tell the user.
- Self-check: `scripts/status.sh`; deeper audits are explicit.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work — except the explicit `/agentspace-update` flow.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
