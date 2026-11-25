# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): module rules and discipline. Read before any experiment, code change or iteration work; keep in context with `tests.md` and `iterations.md`.

## agentspace mode
hybrid

## Project Overview

<!-- One line: what this project does -->

## Host Repositories

<!-- The host project's structure and key paths; code lives in the host repos (the ledger is its own git repo). Name the repos that matter with their role and entry files — filled in at init from analysis plus the user's confirmation. -->

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`); one path per line, relative to the project root or absolute outside it.
- **Confirmation**: registering or removing a repo needs the user's explicit confirmation; the ledger itself is never registered.
- **Forms**: embedded (the host ignores `AGENTSPACE/` via `.gitignore` or `.git/info/exclude`) or separated (outside the tree); derived, never stored.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only on exit 0; an unregistered repo (exit 2) is registered first, with the user's confirmation. Exit codes and hygiene rules: agentspace-code-clean skill.
- **Messages**: no bookkeeping id (`plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN`) and no ledger narration in a code commit; attribution lives in the iteration readme's host SHAs.
- **Files**: the gate blocks experiment artifacts and large blobs and warns on data files (thresholds and patterns: agentspace-code-clean skill). On a block: unstage, move the file into `iteration_NNNN/data/`, offer a `.gitignore` line (the user decides).
- **Standalone mode**: registered repos are the work object, exempt from the whitelist semantics (doctor [13] stays silent).
- **Audits**: doctor [14] (registry consistency, embedded shield, hot unregistered repos); [15] (recent commits — report-only, history never rewritten).

## Layout

One entry file `<module>.md` beside its directory `<module>/` — plan, iterations, exp, data, examples, utils, tests, notes — plus `register.md`, `handoff/index.md`, the plugin-managed `templates/` and `scripts/` (replaced by updates, never edited), and the `.agentspace-*` files (repo registry, whitelist, version, architecture).

## Modules

### plan — tasks (plan.md + plan/)
- One task = one or more plans; ids increase globally and are never reused. A new task or goal opens one; a clear end (done / failed / abandoned) closes it.
- `scripts/new-plan.sh "Title" [--base NNNN] [--claim NNNN]` → fill `plan/todo/NNNN-*.md` (goal / background / steps) → `scripts/complete-plan.sh <id> <done|failed|abandoned> "result"`.
- Base plans (`plan/base/`, ids `base:NNNN`) are direction anchors — the base constraint of every plan, iteration and exp derived from them (a derived plan passes `--base NNNN`). Lifecycle and user review: agentspace-base-plan skill.

### iterations — code-change iterations (iterations.md + iterations/)
- One code or repository state change while executing a plan; often carries experiment validation (readme + `data/`). Belongs to exactly one plan; created for a meaningful change only (simple edits get none), after the user confirms; closed when results are on disk and the readme is complete.
- `scripts/new-iteration.sh <plan-id> "this round's change"` → work, keep the readme current → `scripts/close-iteration.sh <id> "result"`.
- The readme's 环境 section records the host repo's start and end SHAs; a key code change saves `git diff <start>..<end>` into `iteration_NNNN/data/` — where all experiment output goes too (gitignored): point the program's output there, redirect, or move files in afterwards.

### exp — experiment records (exp.md + exp/)
- A registered experiment GOAL (measurement / verification / survey); one exp = one goal holding a group of rounds. Plans say why/what, iterations change code, exp measures it; an exp may link a plan or an iteration (the 关联 index columns).
- Enrollment: only a new goal, only on the user's `/agentspace-exp` or a proposal the user confirms; routine correctness-verification runs are not enrolled by default. Follow-up rounds fold into the open exp (report them, no second confirmation); a closed exp is reopened first (`scripts/reopen-exp.sh`); unclear ownership → ask the user.
- Configs, records, rounds and closing: agentspace-exp skill (configs in `examples/exp_spec/`, local records in `exp/exp_data/`); design alignment and reports: the better-exp skills.

### data — shared data (data.md + data/)
- Data several experiments share (training sets, model weights, preprocessed data), possibly symlinks: put it in `data/` and register it in `data.md`; `data/` is entirely gitignored.

### examples — experiment configs (examples.md + examples/)
- Reusable config files (YAML / JSON) — `tests/` holds the entry scripts, `examples/` the configs (registered in `examples.md`). An enrolled experiment's configs live in `examples/exp_spec/exp_NNNN/`, indexed by the 配置 column of `exp/index.md`.

### utils — reusable tools (utils.md + utils/)
- Frequently used helpers (plotting, machine status, run status, log analysis): check `utils.md` first and reuse rather than rewrite; a new tool goes to `utils/` with a row in `utils.md`.

### tests — environment and tests (tests.md + tests/)
- `tests.md` is the single source of truth for the experiment environment (container / conda / GPU / dependencies) and the test-script index: update it the same day the environment changes; test scripts go to `tests/` and are registered.

### notes — persistent knowledge (notes.md + notes/)
- Transferable conclusions and pitfalls. Distill lessons when a plan completes (review its iterations) and the moment a pitfall turns up. Every note names its 来源 (`plan:NNNN` / `iteration_NNNN` / `exp_NNNN`); an iteration-sourced note links that readme in 详情. Template `templates/note.md`.

### register — on-demand modules (register.md)
- Modules added as needed (e.g. `visualization.md` + `visualization/`): confirm with the user → `scripts/register-module.sh <name> "purpose"`.

### handoff — one-shot session handoffs (handoff/)
- One-time context snapshots written at session close and destroyed when read; several can coexist (`handoff/index.md`). Only via `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (agentspace-handoff skill); every write goes through `scripts/handoff.sh`.

## Reading Rules

1. **Always in context**: this file, `tests.md`, `iterations.md`. Lost (after a compaction) or unsure → re-read.
2. Read `plan.md` when the task touches a plan (`exp.md` when experiments are enrolled). **Resuming a session**: with a handoff, read `handoff/index.md` and consume the newest first; otherwise read 当前状态 · 下一步 in `iterations/latest/readme.md`.
3. Folder contents (`plan/`, `iterations/`, `utils/`, …) are read on demand, never preloaded.

## Discipline

Rule levels: `[MUST]` — violation damages or is irreversible · `[SHOULD]` — best practice · `[MAY]` — optional.

- **[MUST] Scripts only**: `plan.md`, `iterations.md`, `exp.md`, `plan/index.md`, `iterations/index.md`, `exp/index.md`, `.agentspace-repos` — rewritten by `scripts/` only, never by hand.
- **[MUST] Confirm before creating**: plans and iterations are created only with the user's explicit confirmation; simple changes get neither. An exp is enrolled only for a new goal and only with the user's confirmation; a correctness-verification run gets one proposal at most, none without confirmation.
- **[MUST] Base plans are immutable**: never modify a file under `plan/base/` after activation — its checksum is pinned, a change is corruption that doctor reports. A base plan that proves wrong is reported to the user; only the user changes direction (a new base plan). Drafts wait for the user's review: write it, end the session, activation needs the user's explicit approval.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo (see Registered Code Repositories); an unregistered repo is registered first, with the user's confirmation.
- **[MUST] Parallel work**: parallel plans default to the host agent's native worktree feature. The agentspace-parallel skill (PR-like local lanes) is deprecated — kept, fix-only — and used only on the user's explicit request, or when native worktrees are unsuitable and the agent proposes it once with a reason and the user confirms. Native worktrees:
  - A worktree does not carry `AGENTSPACE/`: call the ledger scripts and the commit gate through the project root that holds it; the gate takes the worktree path as its repo argument.
  - Merge back as exactly one squash commit per repo per plan: absorb the mainline and re-test first; no fast-forward, no merge commit on the mainline.
  - Parallel sessions coordinate outside the ledger: `.locks/` — take `.locks/ledger/` (mkdir lock, `as_lock` semantics) before writing a content document; scripts lock themselves — and the deprecated skill's `worktrees/` live at the PROJECT ROOT, never inside `AGENTSPACE/`; an embedded-form host repo ignores both.
- **[MUST] Wrap-up**: before ending project work — ① update 当前状态 · 下一步 of the in-progress readme ② run `scripts/doctor.sh` (fix hard errors; report warnings) ③ milestone commit.
- **[MUST] On script errors**: never hand-edit tables; run `scripts/doctor.sh` to locate the problem and agree on a repair with the user — a one-time manual fix the user explicitly confirmed is the only exception.
- **[MUST] Guard the user rules**: entries under User Rules change only with the user's explicit confirmation. Propose one only for work in the current session or when the user's instruction has the force of a standing rule (with evidence); a declined proposal is not repeated.
- **[MUST] Code hygiene**: code, comments and commit messages in a registered repo follow the agentspace-code-clean skill (passive layer, on by default) — comments describe intent and constraints only: no process narration, no machine identifiers or secrets. Violations are reported by the commit gate and the code-clean review; fixes are user-driven, and cleaning existing code or history only on the user's explicit request (CLEANUP flow).
- Content documents (plan docs, iteration readmes, exp manuals, notes, utils, tests) are written by the agent from the `templates/` templates.
- Cross-references use ids only — `plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN`; never paths, never `latest` (it flips).
- **Milestone commits** (triggers): plan created / completed · base plan created / activated / superseded / voided · iteration created / closed · exp created / completed / reopened · module registered · note written · `tests.md` environment changed · examples / data registered · user rule written · update applied → `git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"`; tell the user. Stage the change's own paths — never the whole ledger.
- agentspace runs git only inside `AGENTSPACE/`; commits in code repos go through the commit gate. Code state is recorded by commit SHA (the diff against host HEAD saved to `data/` when needed).
- Self-check: `scripts/status.sh`; `scripts/doctor.sh` after every wrap-up and whenever corruption is suspected.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
