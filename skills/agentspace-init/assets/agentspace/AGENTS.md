# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): module rules and discipline. Read before any plan, experiment, code change or iteration work; keep in context with `env.md` and `iterations.md`.

## agentspace mode
hybrid

## Project Overview

<!-- One line: what this project does -->

## Host Repositories

<!-- The host project's structure and key paths; code lives in the host repos (the ledger is its own git repo). Name the repos that matter with their role and entry files. -->

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`); one path per line, relative to the project root or absolute outside it.
- **Confirmation**: registering or removing a repo needs the user's explicit confirmation; the ledger itself is never registered.
- **Forms**: embedded (the host ignores `AGENTSPACE/` via `.gitignore` or `.git/info/exclude`) or separated. The form is derived, never stored.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only on exit 0; an unregistered repo is registered first, with the user's confirmation. Exit codes and hygiene rules: agentspace-code-clean skill.
- **Messages**: no bookkeeping id (`plan:NNNN` / `iteration_NNNN`) and no ledger narration in a code commit. Attribution lives in the iteration readme's host SHAs.
- **Files**: the gate blocks experiment artifacts and large blobs and warns on data files. On a block: unstage, move the file into `iteration_NNNN/data/`, offer a `.gitignore` line (the user decides).
- **Standalone mode**: registered repos are the work object, exempt from the whitelist semantics (doctor [13] stays silent).
- **Audits**: doctor audits registry consistency, the embedded shield, recent commits and workspace integrity; deeper audits are explicit.

## Layout

`plan.md` is the script-maintained entry view beside `plan/`. Each plan is a package directory under `plan/todo/NNNN-slug/` or `plan/done/NNNN-slug/`. Other modules use `<module>.md` beside `<module>/` — iterations and notes — plus `env.md`, `register.md`, `handoff/index.md`, the plugin-managed `templates/` and `scripts/` (never edited by hand), and the `.agentspace-*` files. `data.md` + `data/` and `utils.md` + `utils/` appear when enabled.

## Modules

Where content goes:

| Content | Home |
| --- | --- |
| A development or experiment plan | `plan.md` row + `plan/todo/NNNN-slug/` package |
| A step that changes code | `iterations.md` row + `iterations/iteration_NNNN/readme.md` (code-change anchor) |
| A run for a plan (incl. its iterations) | result row/note in `progress.md` + local artifacts under the package's `content/runs/r<N>/` |
| Plan-specific configuration, examples, research, reports or runs | the package's `content/` categories, registered in `content_index.md` |
| How the project runs | `env.md` |
| A lesson that outlives its plan | `notes/` + a row in `notes.md`, source id required |
| Inputs several plans share | `data/` + a row in `data.md` (on-demand module; gitignored) |
| A tool that reads or writes this ledger | `utils/` + a row in `utils.md` (on-demand module) |
| Reusable configs and test scripts | the code repositories, versioned with the code |
| A recurring workflow of its own | a workspace module: `<name>.md` + `<name>/` + a `register.md` row |
| A context snapshot for the next session | `handoff/` + a `handoff/index.md` row |

### plan packages — dev-plan and exp-plan

- One task = one or more plans; numeric ids increase globally and are never reused. A plan package contains required `plan.md`, `progress.md`, `content_index.md`, and `content/{config,examples,research,reports,runs}/`. Optional root documents are limited to `design.md`, `research.md`, `report.md`, and script-owned `revisions.md`; no arbitrary root Markdown is allowed.
- `dev-plan` covers features, fixes, refactors, releases and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds. One experiment goal = one `exp-plan`; follow-up rounds stay in the same package. An `exp-plan` requires `report.md` before completion.
- Scripts:
  ```bash
  AGENTSPACE/scripts/new-plan.sh "English title" [--kind dev|exp] [--claim NNNN]
  AGENTSPACE/scripts/start-plan.sh <id>
  AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
  AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
  AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result"
  ```
- Initial authoring fills the templates created by `new-plan.sh`. `start-plan.sh` validates the package and pins the SHA-256 of `plan.md` in `plan/index.md`. After activation, the agent must not modify `plan.md`; a user-requested change names the plan and the exact section, and goes only through `revise-plan.sh`, which records the instruction and hashes in `revisions.md`.
- `progress.md` is the agent-maintained execution document: current state, tasks or rounds, blockers, proposed contract changes, verification, related iterations, outcome and append-only log. When the agent finds a contract problem, it writes `Proposed contract changes` and reports the user; it never edits `plan.md`.
- `content/` root holds directories only. Standard categories are fixed: `config`, `examples`, `research`, `reports`, `runs`. `content_index.md` records every logical file or bundle, provenance, writer, Git policy and status. `runs/` is local-only and gitignored: one bundle per run (`content/runs/r1/`, …) registered in `content_index.md` (`local`) and cited in `progress.md`. Use `content/` for plan-scoped material, not reusable code-repo configs or tests.
- `plan/todo/` and `plan/done/` position, `progress.md` status, `plan.md` view rows and `plan/index.md` must agree. Only scripts edit `plan.md` and `plan/index.md`; `scripts/plan-check.py` validates package structure, acceptance traceability, content registration and completion.

### iterations — code-change steps

- An iteration is one code state change inside an active `dev-plan` (or a linked implementation step), belongs to exactly one plan, and closes when its results are on disk. One plan may span several iterations.
- `scripts/new-iteration.sh <plan-id> "content"` requires an active plan package; it records the link in that package's `progress.md`, never in the pinned `plan.md`. `scripts/close-iteration.sh <id> "result"` freezes the readme and appends the result to the parent `progress.md` Log.
- `progress.md` is the single daily status surface. The iteration readme is a code-change anchor only (Goal, Code changes, Environment with host start/end SHAs, Result, Log); replay diffs with `git -C <host> diff <start>..<end>`. Never store diffs or runs in gitignored `iteration_NNNN/data/` (legacy only).

### env, data and utils — environment and on-demand modules

- `env.md` is the single source of truth for how the project runs. Update it the same day the environment changes.
- `data/` and `utils/` exist only when needed: `scripts/optional-module.sh enable data|utils` creates one after confirmation; `disable` removes one that holds nothing. Organize both by topic, not as a flat dump.
- An output that becomes a shared input is registered in `data.md`; ordinary run output stays in the plan package's `content/runs/` that produced it.

### notes, register and handoff

- `notes/`: transferable conclusions and pitfalls; distill when a plan completes and when a pitfall turns up. Every note names its Source (`plan:NNNN` or `iteration_NNNN`); an iteration-sourced note links that readme in Details.
- `register.md`: modules added as needed with `scripts/register-module.sh <name> "purpose"`.
- `handoff/`: one-time context snapshots written and consumed only through the handoff command interface.

## Reading Rules

1. **Always in context**: this file, `env.md`, `iterations.md`. Lost or unsure after compaction → re-read.
2. Read `plan.md` for the plan list; open a package's `plan.md`, `progress.md`, `content_index.md` and only the optional documents the task needs. Never preload all plan packages or `content/` files.
3. Resuming work: upcoming handoff first when present; otherwise the active plan's `progress.md` Current state and the latest iteration readme.

## Discipline

Rule levels: `[MUST]` violate = damage/irreversible · `[SHOULD]` best practice · `[MAY]` optional.

- **[MUST] Scripts only**: `plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md`, `register.md`, `.agentspace-repos` — rewritten by `scripts/` only. `progress.md` and optional working documents are agent-maintained from their templates; `content_index.md` is validated against the filesystem.
- **[MUST] Confirm before creating**: plans and iterations are created only with the user's confirmation; simple changes get neither. An `exp-plan` is proposed only for a meaningful experiment goal the user confirms.
- **[MUST] Protect the plan contract**: `plan.md` is filled once during explicit plan creation. After `start-plan.sh` pins its hash, the agent may change it only through `revise-plan.sh` after the user explicitly identifies the plan and section. A hash mismatch is reported to the user and never auto-repaired. The agent reports discovered contract problems in `progress.md`'s Proposed contract changes section.
- **[MUST] Template discipline**: use the plugin templates and allow-listed optional documents only. Do not invent root Markdown files, headings, table columns, statuses, content categories or management policies. Structural and semantic issues are reported; package validation is deterministic.
- **[MUST] Correct historical errors on discovery**: records in `progress.md`, iteration readmes, notes or indexes that contradict verified facts are corrected with evidence in the same session; append `- <date> corrected: <what> (evidence: <path / SHA / document>)` to the Log or `> correction: ...`. `plan.md` is always report-only to the agent; user rules need explicit confirmation. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo; an unregistered repo is registered first with confirmation.
- **[MUST] Parallel work**: parallel plans default to the host agent's native worktree feature. The agentspace-parallel skill (PR-like local lanes) is deprecated — kept, fix-only — and explicit-use only. A worktree does not carry `AGENTSPACE/`: call ledger scripts and the commit gate through the project root that holds it. Merge back as one squash commit per repo per plan after absorbing mainline and retesting. Coordinate writes through `.locks/` using `as_lock`.
- **[MUST] Wrap-up**: before ending project work — update the active `progress.md` Current state (including next steps in its bullets) and commit any uncommitted agent-written `progress.md`, note or `env.md` changes by path (transition scripts already committed their own paths). Doctor is not a fixed step: deeper audits are explicit (`/agentspace-doctor`).
- **[MUST] On script errors**: never hand-edit script-managed tables; report the error and propose `/agentspace-doctor` after user agreement. A one-time manual fix explicitly confirmed by the user is the only exception.
- **[MUST] Guard the user rules**: entries under User Rules change only with explicit confirmation.
- **[MUST] Code hygiene**: code, comments and commit text in registered repos follow agentspace-code-clean. Cleanup of existing code/history happens only on explicit request.
- Content documents (plan docs, progress.md, optional plan documents, notes, env, utils) are written from the shipped templates; arbitrary root Markdown is not allowed in a plan package.
- Cross-references identify records by id — `plan:NNNN` / `iteration_NNNN`. Never link `latest` or hard-code `plan/todo` paths in durable records; relative links to fixed locations such as `iterations/iteration_NNNN/readme.md` are allowed.
- **Milestone commits**: transition scripts (plan, iteration, add-plan-doc, register-module, optional-module) auto-commit only their own paths in `AGENTSPACE/` (`--no-commit` or `AGENTSPACE_NO_AUTO_COMMIT=1` opts out; never run without `AGENTSPACE/.git`). Agent-written changes (note written · `env.md` changed · `progress.md` updates · user rule written · update applied) are staged by path and committed by the agent; tell the user.
- agentspace runs git only inside `AGENTSPACE/`; commits in code repos go through the commit gate. Code state is recorded by commit SHA.
- Self-check: `scripts/status.sh`; deeper audits are explicit.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work — except the explicit `/agentspace-update` flow.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
