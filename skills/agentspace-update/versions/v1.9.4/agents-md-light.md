# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): module rules and discipline. Read before any planning or project-iteration work; keep this file in context.

## agentspace mode
hybrid

## agentspace edition
light

## Project Overview

<!-- One line: what this project does -->

## Host Repositories

<!-- The host project's structure and key paths; the ledger is its own git repo and here only tracks task state. Name the repos that matter with their role and entry files — filled in at init from analysis plus the user's confirmation. -->

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`); one path per line, relative to the project root or absolute outside it.
- **Confirmation**: registering or removing a repo needs the user's explicit confirmation; the ledger itself is never registered.
- **Forms**: embedded (the host ignores `AGENTSPACE/` via `.gitignore` or `.git/info/exclude`, so its history holds neither content nor gitlink) or separated (outside the tree). The form is derived, never stored.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only on exit 0; an unregistered repo (exit 2) is registered first, with the user's confirmation. Exit codes and hygiene rules: agentspace-code-clean skill.
- **Messages**: no bookkeeping id (`plan:NNNN` / `base:NNNN`) and no ledger narration in a code commit. Attribution lives in the code repo's own commits.
- **Files**: the gate blocks experiment artifacts and large blobs and warns on data files (thresholds and patterns: agentspace-code-clean skill). On a block: unstage the file and offer a `.gitignore` line (the user decides).
- **Standalone mode**: registered repos are the work object, exempt from the whitelist semantics (doctor [13] stays silent).
- **Audits**: doctor [14] (registry consistency, embedded shield, hot unregistered repos); [15] (recent commits — report-only, history never rewritten).

## Layout

One entry file `<module>.md` beside its directory `<module>/` — here `plan.md` + `plan/` (entry view, index, todo/, done/, base/) only; the other modules come with the expansion. The ledger also holds the plugin-managed `templates/` and `scripts/` (sole writers of index and entry state and of the commit gate; scripts of uninitialized modules refuse with a hint) and the `.agentspace-*` files (repo registry, whitelist, version, architecture). In a full workspace `env.md`, `notes.md`, `register.md` and `handoff/` come with the expansion; `data` and `utils` are enabled on demand.

## Modules

### plan — tasks (plan.md + plan/)
- One task = one or more plans; ids increase globally and are never reused. A new task or goal opens one; a clear end (done / failed / abandoned) closes it.
- `scripts/new-plan.sh "Title" [--base NNNN] [--claim NNNN]` → fill `plan/todo/NNNN-*.md` (goal / background / steps) → `scripts/complete-plan.sh <id> <done|failed|abandoned> "result"`.
- Base plans (`plan/base/`, ids `base:NNNN`) are direction anchors — the base constraint of every plan derived from them (a derived plan passes `--base NNNN`) — and are listed in the Base section of `plan.md`. They are immutable once activated (see Discipline); lifecycle and user review: agentspace-base-plan skill.

### Uninitialized modules (light workspace)
This workspace was created by `/agentspace-init-light` and holds the plan module only; iterations, exp, env, notes, register and handoff are not initialized — their scripts (new-iteration.sh, new-exp.sh, handoff.sh, register-module.sh, …) refuse with a hint. Run `/agentspace-update` to expand it to the full workspace when they are needed. All plan data and user content are kept. `data` and `utils` stay on demand in the expanded workspace.

## Reading Rules

1. **Always in context**: this file. Lost (after a compaction) or unsure → re-read.
2. Read `plan.md` when the task relates to a plan. A light workspace has no iterations, exp or handoff modules, so their entry files are not read.
3. Folder contents (`plan/`, …) are read on demand, never preloaded.

## Discipline

Rule levels: `[MUST]` — violation damages or is irreversible · `[SHOULD]` — best practice · `[MAY]` — optional.

- **[MUST] Scripts only**: `plan.md`, `plan/index.md`, `.agentspace-repos` — rewritten by `scripts/` only, never by hand.
- **[MUST] Confirm before creating**: a plan is created only with the user's explicit confirmation; simple changes get none.
- **[MUST] Base plans are immutable**: never modify a file under `plan/base/` after activation — its checksum is pinned, a change is corruption that doctor reports. A base plan that proves wrong is reported to the user; only the user changes direction (a new base plan). Drafts wait for the user's review: write it, end the session, activation needs the user's explicit approval.
- **[MUST] Correct historical errors on discovery**: when a plan record or plan document contradicts verifiable current facts (code, commits, current index rows, a newer authoritative document), correct or delete the wrong statement in the same session — never copy it forward or wait for a plan close. An active `plan/base/` file is never edited — report it. Plan Background/Approach facts and bookkeeping (Related, checkboxes) are corrected with evidence and a `- <date> corrected: <what> (evidence: <sha / path / document>)` line (or `> correction:`); plan goals/direction/acceptance and user rules need the user's confirmation. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh <repo> "<message>"` before committing in a registered repo (see Registered Code Repositories); an unregistered repo is registered first, with the user's confirmation.
- **[MUST] Parallel work**: parallel plans default to the host agent's native worktree feature. The agentspace-parallel skill (PR-like local lanes) is deprecated — kept, fix-only — and used only on the user's explicit request, or when native worktrees are unsuitable and the agent proposes it once with a reason and the user confirms. Native worktrees:
  - A worktree does not carry `AGENTSPACE/`: call the ledger scripts and the commit gate through the project root that holds it; the gate takes the worktree path as its repo argument.
  - Merge back as exactly one squash commit per repo per plan: absorb the mainline and re-test first; no fast-forward, no merge commit on the mainline.
  - Parallel sessions coordinate outside the ledger through `.locks/`: take `.locks/ledger/` (mkdir lock, `as_lock` semantics) before writing a content document; scripts lock themselves. The deprecated skill's `worktrees/` also live at the PROJECT ROOT, never inside `AGENTSPACE/`; an embedded-form host repo ignores both.
- **[MUST] Wrap-up**: before ending project work — ① update the in-progress plan document (steps / result) ② milestone commit. Doctor is not a fixed step: deeper audits are explicit (`/agentspace-doctor`).
- **[MUST] On script errors**: never hand-edit tables; report the error and propose `/agentspace-doctor` — run it only after the user agrees. A one-time manual fix the user explicitly confirmed is the only exception.
- **[MUST] Guard the user rules**: entries under User Rules change only with the user's explicit confirmation. Propose one only for work in the current session or when the user's instruction has the force of a standing rule (with evidence); a declined proposal is not repeated.
- **[MUST] Code hygiene**: code, comments and commit messages in a registered repo follow the agentspace-code-clean skill (passive layer, on by default) — comments describe intent and constraints only: no process narration, no machine identifiers or secrets. Violations are reported by the commit gate and the code-clean review. Fixes are user-driven; cleaning existing code or history happens only at the user's explicit request (CLEANUP flow).
- Content documents (plan documents) are written by the agent from the `templates/` templates.
- Cross-references use ids only — `plan:NNNN` / `base:NNNN`; never paths, never `latest` (it flips).
- **Milestone commits** (triggers): plan created / completed · base plan created / activated / superseded / voided · user rule written · update applied → `git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"`; tell the user. Stage the change's own paths — never the whole ledger.
- agentspace runs git only inside `AGENTSPACE/`; commits in code repos go through the commit gate. Code state is recorded by commit SHA.
- Self-check: `scripts/status.sh`; deeper audits are explicit — `/agentspace-doctor` on request.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during project work — except the explicit `/agentspace-update` flow, which must read the changelog chain.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
