# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): module rules and discipline. Read before any experiment, code change or iteration work; keep in context with `env.md` and `iterations.md`.

## agentspace mode
hybrid

## Project Overview

<!-- One line: what this project does -->

## Host Repositories

<!-- The host project's structure and key paths; code lives in the host repos (the ledger is its own git repo). Name the repos that matter with their role and entry files — filled in at init from analysis plus the user's confirmation. -->

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`); one path per line, relative to the project root or absolute outside it.
- **Confirmation**: registering or removing a repo needs the user's explicit confirmation; the ledger itself is never registered.
- **Forms**: embedded (the host ignores `AGENTSPACE/` via `.gitignore` or `.git/info/exclude`) or separated (outside the tree). The form is derived, never stored.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only on exit 0; an unregistered repo (exit 2) is registered first, with the user's confirmation. Exit codes and hygiene rules: agentspace-code-clean skill.
- **Messages**: no bookkeeping id (`plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN`) and no ledger narration in a code commit. Attribution lives in the iteration readme's host SHAs.
- **Files**: the gate blocks experiment artifacts and large blobs and warns on data files (thresholds and patterns: agentspace-code-clean skill). On a block: unstage, move the file into `iteration_NNNN/data/`, offer a `.gitignore` line (the user decides).
- **Standalone mode**: registered repos are the work object, exempt from the whitelist semantics (doctor [13] stays silent).
- **Audits**: doctor [14] (registry consistency, embedded shield, hot unregistered repos) and [15] (recent commits — report-only).

## Layout

One entry file `<module>.md` beside its directory `<module>/` — plan, iterations, exp, notes — plus `env.md`, `register.md`, `handoff/index.md`, the plugin-managed `templates/` and `scripts/` (never edited by hand), and the `.agentspace-*` files. `data.md` + `data/` and `utils.md` + `utils/` appear when their on-demand module is enabled.

## Modules

Where content goes — pick the row by what the content is:

| Content | Home |
| --- | --- |
| A task or goal | `plan.md` row + `plan/todo/NNNN-*.md` (closed ones move to `plan/done/`) |
| A step that changes code | `iterations.md` row + `iterations/iteration_NNNN/` (readme + `data/`) |
| A registered experiment (user-designated as important) | `exp.md` row + manual under `exp/<state>/`, configs in `exp/exp_spec/exp_NNNN/`, full records in `exp/exp_data/exp_NNNN/` |
| A run inside an iteration (parameters → results) | a row in the readme's Run log table + artifacts under `iteration_NNNN/data/runs/r<N>/` |
| How the project runs | `env.md` |
| A lesson that outlives its plan | `notes/` + a row in `notes.md`, source id required |
| Inputs several experiments share | `data/` + a row in `data.md` (on-demand module; gitignored) |
| A tool that reads or writes this ledger | `utils/` + a row in `utils.md` (on-demand module) |
| Reusable configs and test scripts | the code repositories, versioned with the code |
| A recurring workflow of its own | a workspace module: `<name>.md` + `<name>/` + a `register.md` row |
| A context snapshot for the next session | `handoff/` + a `handoff/index.md` row |

### plan and iterations — tasks and code-change steps
- One task = one or more plans; ids increase globally and are never reused. An iteration is one code state change inside a plan, belongs to exactly one plan, and closes when its results are on disk.
- The readme Environment section records the host repo's start and end SHAs. For a key change save `git diff <start>..<end>` into `iteration_NNNN/data/`. A run gets one row in the readme Run log table (parameters, config, result, run dir) and its artifacts under `iteration_NNNN/data/runs/r<N>/` — one run's inputs and outputs stay together.
- Base plans (`plan/base/`, ids `base:NNNN`) are direction anchors — the base constraint of every plan, iteration and exp derived from them (a derived plan passes `--base NNNN`). Lifecycle and user review: agentspace-base-plan skill.

### exp — experiment records (exp.md + exp/)
- A registered experiment GOAL (measurement / verification / survey); one exp = one goal holding a group of rounds. Plans say why and what; iterations change code; exp measures the result. An exp may link a plan or an iteration (Links index columns). Enroll only what the user designates as important — ordinary runs live in their iteration.
- Enrollment: only a new goal, only on the user's `/agentspace-exp` or a proposal the user confirms; routine correctness-verification runs are not enrolled by default. Follow-up rounds fold into the open exp (report them, no second confirmation); a closed exp is reopened first (`scripts/reopen-exp.sh`); unclear ownership → ask the user.
- Configs in `exp/exp_spec/exp_NNNN/` (tracked — the config contract), local records in `exp/exp_data/`: the exp skill holds the lifecycle, the better-exp skills the design and the reports.

### env, data and utils — environment and on-demand modules
- `env.md` is the single source of truth for how the project runs. Update it the same day the environment changes.
- `data/` and `utils/` exist only when needed: `scripts/optional-module.sh enable data|utils` creates one (confirm with the user first), `disable` removes one that holds nothing. A module a migration kept (`examples`, `tests`) is registered via `scripts/register-module.sh --adopt <name>`.
- `data/` holds inputs several experiments share (registered in `data.md`, entirely gitignored); `utils/` holds frequently used helpers (registered in `utils.md`, reuse before rewriting). Organize both by topic, not as a flat dump. A run's outputs belong to the iteration that produced them; an output that becomes an input for others is registered in `data.md`.

### notes, register and handoff
- `notes/`: transferable conclusions and pitfalls; distill when a plan completes (review its iterations) and when a pitfall turns up. Every note names its Source (`plan:NNNN` / `iteration_NNNN` / `exp_NNNN`); an iteration-sourced note links that readme in Details.
- `register.md`: modules added as needed (`scripts/register-module.sh <name> "purpose"`, `--adopt <name>` for one that exists).
- `handoff/`: one-time context snapshots written at session close and destroyed when read; several can coexist (`handoff/index.md`). Create/consume them only via `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (every write through `scripts/handoff.sh`).

## Reading Rules

1. **Always in context**: this file, `env.md`, `iterations.md`. Lost (after a compaction) or unsure → re-read.
2. Read `plan.md` when the task touches a plan (`exp.md` when experiments are enrolled). **Resuming a session**: upcoming handoff first, otherwise Current state · next steps in `iterations/latest/readme.md`.
3. Folder contents (`plan/`, `iterations/`, `utils/`, …) are read on demand, never preloaded.

## Discipline

Rule levels: `[MUST]` — violation damages or is irreversible · `[SHOULD]` — best practice · `[MAY]` — optional.

- **[MUST] Scripts only**: `plan.md`, `iterations.md`, `exp.md`, `plan/index.md`, `iterations/index.md`, `exp/index.md`, `.agentspace-repos` — rewritten by `scripts/` only, never by hand.
- **[MUST] Confirm before creating**: plans and iterations are created only with the user's confirmation; simple changes get neither. An exp is enrolled only for a new goal and only with the user's confirmation; a correctness-verification run gets one proposal at most.
- **[MUST] Base plans are immutable**: never modify a file under `plan/base/` after activation — its checksum is pinned, a change is corruption that doctor reports. A base plan that proves wrong is reported to the user; only the user changes direction (a new base plan). Drafts wait for the user's review: write it, end the session, activation needs the user's explicit approval.
- **[MUST] Correct historical errors on discovery**: when a ledger record (plan/iteration/exp/notes/entry tables) contradicts verifiable current facts (code, commits, `env.md`, current index rows, a newer authoritative document), correct or delete the wrong statement in the same session — never copy it forward or wait for a close. Three tiers: an active `plan/base/` file is never edited (report it); factual/bookkeeping statements — plan Related/checkboxes, content documents, script-maintained Summary/Result cells — are corrected with evidence (for a Summary/Result cell run `scripts/revise-iteration.sh`, never hand-edit `iterations.md` or `iterations/index.md`), appending `- <date> corrected: <what> (evidence: <sha / path / document>)` to the Log/Related section or a `> correction: <…>` line; plan goals/direction/acceptance and user-authored rules need the user's confirmation. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo (see Registered Code Repositories); an unregistered repo is registered first, with the user's confirmation.
- **[MUST] Parallel work**: parallel plans default to the host agent's native worktree feature. The agentspace-parallel skill (PR-like local lanes) is deprecated — kept, fix-only — and used only on the user's explicit request, or when native worktrees are unsuitable and the agent proposes it once with a reason and the user confirms. Native worktrees:
  - A worktree does not carry `AGENTSPACE/`: call the ledger scripts and the commit gate through the project root that holds it; the gate takes the worktree path as its repo argument.
  - Merge back as exactly one squash commit per repo per plan: absorb the mainline and re-test first; no fast-forward, no merge commit on the mainline.
  - Parallel sessions coordinate through `.locks/`: take `.locks/ledger/` (mkdir lock, `as_lock` semantics) before writing a content document; scripts lock themselves. The deprecated skill's `worktrees/` live at the PROJECT ROOT, never inside `AGENTSPACE/`; an embedded-form host repo ignores both.
- **[MUST] Wrap-up**: before ending project work — 1) update Current state · next steps of the in-progress readme 2) milestone commit. Doctor is not a fixed step: deeper audits are explicit (`/agentspace-doctor`).
- **[MUST] On script errors**: never hand-edit tables; report the error and propose `/agentspace-doctor` — run it only after the user agrees. A one-time manual fix the user explicitly confirmed is the only exception.
- **[MUST] Guard the user rules**: entries under User Rules change only with the user's explicit confirmation. Propose one only for work in the current session or when the user's instruction has the force of a standing rule (with evidence); a declined proposal is not repeated.
- **[MUST] Code hygiene**: code, comments and commit messages in a registered repo follow the agentspace-code-clean skill (passive layer, on by default) — comments describe intent and constraints only: no process narration, no machine identifiers or secrets. Violations are reported by the commit gate and the code-clean review. Fixes are user-driven; cleanup of existing code or history only at the user's explicit request (CLEANUP flow).
- Content documents (plan docs, iteration readmes, exp manuals, notes, env, utils) are written by the agent from the `templates/` templates.
- Cross-references use ids only — `plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN`; never paths, never `latest` (it flips).
- **Milestone commits** (triggers): plan created / completed · base plan created / activated / superseded / voided · iteration created / closed · exp created / completed / reopened · module registered · note written · `env.md` environment changed · data / utils enabled or registered · user rule written · update applied → `git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"`; tell the user. Stage the change's own paths — never the whole ledger.
- agentspace runs git only inside `AGENTSPACE/`; commits in code repos go through the commit gate. Code state is recorded by commit SHA (the diff against host HEAD saved to `data/` when needed).
- Self-check: `scripts/status.sh`; deeper audits are explicit — `/agentspace-doctor` on request.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work — except the explicit `/agentspace-update` flow, which must read the changelog chain.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
