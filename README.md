# AGENTSPACE

[Chinese documentation](README.zh-CN.md)

A cross-platform plugin that gives experiment- and iteration-driven projects a git-managed agent workspace. It records what you plan, what changed, what you measured and what you learned, separate from the code repositories.

How it works:

- **Delivery** — every feature is an agent skill under `skills/`. ZCode also gets thin `/agentspace-*` command wrappers. A skill is a packaged instruction set the host agent loads and follows.
- **Full workspace** — `/agentspace-init` (or the `agentspace-init` skill) creates `AGENTSPACE/` as an independent git repository plus a root `AGENTS.md` guide. The full workspace contains plan packages, iterations, notes, env and handoff, plus a register for project modules.
- **Light workspace** — `/agentspace-init-light` creates only the plan module. `/agentspace-update` expands it to the full shape later.
- **Ongoing work** — the agent maintains workspace state in sessions involving plans, experiments, code changes or iterations, and commits at milestones.

A light workspace ships the complete `scripts/` + `templates/` set but only the plan module:

- **Module** — `plan.md` + `plan/`, with `dev-plan` and `exp-plan` package directories under `todo/` and `done/`.
- **Refusals** — module-bound scripts for iterations, register and handoff exit with an expansion hint.
- **Growth** — `/agentspace-update` expands it to the full workspace and preserves plan packages and user content.

## Core Concepts

- **The workspace is a ledger.** `AGENTSPACE/` is an independent git repository inside your project. "The ledger" in this README means that repository and the records in it.
- **A plan is a package at a permanent path.** Each plan lives permanently at `plan/NNNN-slug/` (`dev-plan`, `exp-plan` or `research-plan`) and contains required `plan.md`, `progress.md`, `content_index.md` and a fixed classified `content/` tree. Status and parent-child links live in `plan/index.md`.
- **Two plan kinds, one lifecycle.** `dev-plan` covers features, fixes, refactors and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds. Numeric plan ids increase globally and are never reused.
- **`plan.md` is a user-owned contract.** It holds the goal, context, scope, constraints, acceptance criteria and kind-specific design intent. `start-plan.sh` validates the package and pins `plan.md`'s SHA-256. After activation the agent never edits it automatically; a user instruction that names the plan and section is applied only through `revise-plan.sh` and recorded in `revisions.md`.
- **`progress.md` is the execution record.** The agent maintains current state, tasks or rounds, blockers, proposed contract changes, verification evidence, related iterations, outcome and an append-only log. If the agent finds a contract problem, it writes a proposal there and reports it.
- **Templates control structure.** `plan.md`, `progress.md`, `content_index.md`, `design.md`, `research.md`, `report.md` and `revisions.md` are allow-listed document types with fixed headings and table columns. `scripts/plan-check.py` validates structure, acceptance traceability, content registration and completion. Arbitrary root Markdown and invented content categories are rejected.
- **Content is classified and indexed.** `content/` contains only directories: `config`, `examples`, `research`, `reports` and local-only `runs`. `content_index.md` records every logical file or bundle with purpose, source, writer, Git policy and status. Reusable configs and test code still belong to code repositories.
- **Plan → Iteration is strictly one-to-many.** An iteration is one code/state change step inside an active plan and is recorded in that plan's `progress.md`, never by modifying `plan.md`.
- **Entry files are views. The filesystem is the source of truth.** `plan.md` keeps Todo plus the latest 10 Done; full history lives in `plan/index.md`. `iterations.md` and `iterations/index.md` follow the same pattern. Only scripts write these views and indexes.
- **Modules decide where content goes.** Plan, iterations, notes, env and handoff are created by default. `data/` and `utils/` are enabled on demand. A project-specific module is `<name>.md` + `<name>/`, registered in `register.md`.
- **Creation needs your confirmation.** The agent creates a plan or iteration only after you agree. A simple change gets neither.
- **Local data stays local.** `iteration_NNNN/data/`, shared `data/` and each plan's `content/runs/` are gitignored.
- **Two workspace modes.** Hybrid (default) allows references outside `AGENTSPACE/` as-is. Standalone requires everything the workspace runs on to live inside it, or be explicitly whitelisted. Switch with `/agentspace-mode`.
- **Milestone commits.** The workspace commits after each significant state change: plan created/started/revised/completed, iteration opened/closed, module registration, note, environment change or update. The agent tells you when it commits.
- **Commit discipline applies to key code repos.** Registered repositories must pass `commit-check.sh`, so bookkeeping ids and experiment artifacts never leak into code commits.

## Workspace Structure

```text
<project>/
├── AGENTS.md                    # Root guide: background + environment + key repos + read rules
├── worktrees/  .locks/          # Native-worktree lanes; root coordination locks
└── AGENTSPACE/                  # Independent git repo
    ├── AGENTS.md                # Core rules: layout / modules / reading / discipline
    ├── plan.md                  # Script-maintained view: Todo + Done (latest 10)
    ├── plan/
    │   ├── index.md             # Full plan index, statuses and pinned contract hashes
    │   ├── todo/
    │   │   └── 0007-slug/
    │   │       ├── plan.md              # Required user-owned contract
    │   │       ├── progress.md          # Required agent-maintained state and log
    │   │       ├── content_index.md     # Required content manifest
    │   │       ├── content/{config,examples,research,reports,runs}/
    │   │       └── design.md|research.md|report.md|revisions.md  # Optional allow-listed docs
    │   └── done/                # Completed packages move here unchanged as contracts
    ├── iterations.md            # Entry: in-progress + latest completed (10)
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}
    ├── env.md                   # How the project runs
    ├── notes.md + notes/        # Transferable conclusions with source ids
    ├── register.md              # Project-defined modules
    ├── handoff/                 # Explicit context snapshots
    ├── scripts/ templates/      # Plugin-managed; never edited by hand
    └── .agentspace-*            # Mode, registry, version and architecture metadata
```

## Plan Package Lifecycle

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--kind dev|exp] [--claim NNNN]
AGENTSPACE/scripts/start-plan.sh <id>
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result"
```

1. `new-plan.sh` creates the schema-defined package and content directories.
2. The agent fills `plan.md`, `progress.md` and `content_index.md` from their templates.
3. `start-plan.sh` validates the ready package and pins `plan.md`'s SHA-256.
4. Work is recorded in `progress.md`; code changes use iterations; experiment runs use Rounds and `content/`.
5. `complete-plan.sh` validates acceptance evidence, content registration, report requirements and contract integrity, then closes the package in place (status updated in `plan/index.md`).

`plan.md` is never silently rewritten. The agent reports discovered problems under `progress.md` → `Proposed contract changes`. A change proceeds only when the user names the plan and section; `revise-plan.sh` replaces exactly that section and appends an audit entry.

## Commands and Skills

Explicit workflows use thin commands: `/agentspace-plan`, `/agentspace-init`, `/agentspace-init-light`, `/agentspace-update`, `/agentspace-doctor`, `/agentspace-status`, `/agentspace-mode`, `/agentspace-handoff-produce` and `/agentspace-handoff-consume`. On platforms without commands (or when naming the skill directly), invoke the matching skill by name.

**Plan creation has one explicit entry: `/agentspace-plan` (the `agentspace-plan` skill).** It creates `dev-plan` (engineering work), `exp-plan` (one experiment hypothesis goal) or `research-plan` (a budget-envelope research loop combining experiments and engineering), confirms the goal and kind with you, fills the templates and pins `plan.md`. Installing or using the plugin never creates a plan by itself. The daily `agentspace` skill only manages existing plans, iterations and notes; `agentspace-better-exp` only interrogates experiment design and hands the confirmed design to `agentspace-plan`. Once you approve and launch a `research-plan` budget envelope, its child plans are created and closed autonomously by that parent research loop (`AGENTSPACE/rule/research.md`), stopping on hard interrupts such as budget limits or machine failure (machine failures are only reported — never self-repaired on the host).

`agentspace-better-exp-report` guides tracked reports and figures. `agentspace-code-clean` supplies passive hygiene rules and explicit cleanup procedures. Parallel code changes use the host's native worktree capability.

## Safety and Gates

- **Contract integrity** — `plan/index.md` pins `plan.md`; doctor reports any mismatch and never repairs it.
- **Template validation** — `plan-check.py` checks frontmatter, headings, tables, statuses, acceptance coverage, task/round traceability, content registration and completion evidence.
- **Scripts only for views** — `plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md` and register tables are maintained by scripts.
- **Commit gate** — `commit-check.sh` blocks bookkeeping ids, experiment-output signatures, large blobs and `AGENTSPACE/` content in registered code repositories. Code hygiene rules are built into the default workflow.
- **Update safety** — update preflight, rollback tags and deterministic asset replacement are atomic. Version 2.0 refuses in-place upgrades from 1.x workspaces; an explicit continuation tool can import unfinished 1.x work into v2 with full backup.

## Plugin Structure

```text
.zcode-plugin/plugin.json         # ZCode manifest
.codex-plugin/plugin.json         # Codex manifest
kimi.plugin.json                  # Kimi manifest
commands/                         # Thin command wrappers delegating to skills
├── agentspace-init.md
├── agentspace-init-light.md
├── agentspace-update.md
├── agentspace-doctor.md
├── agentspace-status.md
├── agentspace-mode.md
├── agentspace-plan.md
├── agentspace-handoff-produce.md
└── agentspace-handoff-consume.md
skills/                           # Portable functional units
├── agentspace/                   # Daily management
├── agentspace-init/              # Initialization + templates/assets
├── agentspace-init-light/        # Light initialization
├── agentspace-update/            # Updates, refusal rules and version archives
├── agentspace-doctor/            # Deep audit
├── agentspace-status/            # Status workbench
├── agentspace-mode/              # Mode control
├── agentspace-plan/              # Sole explicit plan-creation entry (dev / exp / research)
├── agentspace-handoff/           # Session handoffs
├── agentspace-code-clean/        # Code/comment/commit hygiene
├── agentspace-better-exp/        # Experiment-design interrogation
└── agentspace-better-exp-report/ # Experiment report guidance
tests/ self-test.sh verify-release.sh rehearse-update.sh new-version.sh   # Release tooling
benchmark/                                                               # Release-line benchmark
```

## Lifecycle Hooks

The plugin ships optional lightweight lifecycle hooks without touching your global host configuration. Hooks are convenience guardrails only — AGENTSPACE rules and hard invariants live in `AGENTSPACE/AGENTS.md` and `AGENTSPACE/rule/` and are checked by workspace scripts, so workspaces work the same with hooks disabled: (`~/.kimi-code/config.toml`, Codex or ZCode user hook files stay untouched):

- **PreToolUse** — blocks direct file edits to script-maintained workspace files (`AGENTSPACE/plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md`, `register.md`) and to started or completed plan package `plan.md` files, pointing you to the scripts or `progress.md` instead. Draft `plan.md` files before start and `progress.md` remain editable by the agent. It also blocks a plain `git commit` in a registered code repository when `commit-check.sh` is bypassed; ledger commits and repos outside the registry are unaffected.
- **SessionStart** (`startup` / `resume` / `compact`) — injects a short run card (under 1,200 characters) with active plans, current step, next unchecked task, host branch and short commit, and whether the ledger has uncommitted changes. After context compaction it re-injects the current state card. It never runs when the workspace has no `AGENTSPACE/` ledger.
- **Stop** — a one-time gentle reminder when the agent is about to finish a turn while the `AGENTSPACE/` ledger still has uncommitted files. It never commits or edits files itself: it exits with a single reminder message telling the agent to commit agent-edited files by path (or say briefly why they are intentionally uncommitted). It never fires twice for the same unchanged dirty state in a session, never fires on a continuation it triggered (`stop_hook_active`), and never runs when `AGENTSPACE/` is not present.
- **Host packaging and activation**:
  - Kimi Code: declared in `kimi.plugin.json` under `hooks`; active while the plugin is enabled after reinstall/reload of the plugin.
  - ZCode: declared in `hooks/hooks.json`; ZCode enables the hook runner automatically while the plugin is enabled.
  - Codex: declared in `.codex-plugin/plugin.json` under `hooks`. Codex skips plugin hooks whose hash is not trusted yet: review and approve the plugin's hooks in Codex so they can run. Until approved, hooks are simply skipped and sessions continue normally.
- **Turning hooks off (`--no-hooks`)** — any one of these disables hooks instantly (nothing is blocked or injected):
  - Initialize with opt-out: `init-agentspace.sh --no-hooks` or `init-agentspace-light.sh --no-hooks` (creates an empty `AGENTSPACE/.agentspace-hooks-off` marker before the first ledger commit).
  - Turn off for one workspace later: create an empty `AGENTSPACE/.agentspace-hooks-off` file; delete that file to re-enable.
  - Turn off via environment: set `AGENTSPACE_NO_HOOKS=1`.
- Hook errors fail open (exit 0, allow); hooks are a guardrail, not the only security barrier.

## Version Management

- Each release stores `CHANGELOG.md` and `architecture.json` under `skills/agentspace-update/versions/`.
- Updates run a read-only preflight, deterministic asset replacement and post-update verification with rollback tags.
- **v2.0 is a clean break; v1 work can still continue.** The update flow refuses an in-place 1.x → 2.x upgrade before writing anything. To carry a 1.x workspace forward, the continuation tool `skills/agentspace-update/scripts/v1-to-v2.sh <PROJECT_ROOT>` previews with `--dry-run`, then (only with your confirmation) runs `--in-place` or `--export <NEW_PARENT>` to convert open plans, open experiments, open iterations and sourced notes into v2 packages, back everything up under a `pre-v2-migration` git tag and an external `git bundle --all` file, and require doctor 0 issues. Old done plans, base plans and other v1-only files stay reachable in that tag and bundle.
- Conservative update mode confirms the plan before writing; `--force` only skips that confirmation.

## Release History

Entries focus on user-visible changes: new or removed modules, skills and commands, and changes to workflow or collaboration rules. Internal script, validation and scheduling details are omitted or summarized as backend improvements; full details live in each version's `CHANGELOG.md`.

- **v2.5.1** (2026-12-23)
  - **Fixed** — `SKILL-TAXONOMY.md` no longer lives inside `skills/`, so plugin hosts no longer misidentify it as an extra skill; release and regression checks now forbid loose Markdown files directly under `skills/`.
  - **Added** — Explicit `agentspace-plan` skill and `/agentspace-plan` command as the single plan-creation entry for `dev-plan`, `exp-plan` and `research-plan`. Daily `agentspace` and `agentspace-better-exp` no longer create plans themselves, so ordinary tasks using the plugin never trigger unwanted plan creation.

- **v2.5.0** (2026-12-23)
  - **Added** — Research plans with a budget envelope: a new top-level `research-plan` combines experiments and engineering work under one user-approved budget. It automatically creates and finishes child experiment (`exp-plan`) and development (`dev-plan`) plans without pausing the research for extra approvals, and child plans can only be managed by their parent research loop.
  - **Added** — Safer unattended trials: locked evaluation files (`eval_surface`), a script-run trial command that reads real metrics from logs, blocks repeated failed configurations and rolls back unsuccessful code while keeping experiment history; statistical adoption checks with confidence intervals across seeds; and hard stop conditions on budget limits, machine failure (report only — never repair the host machine), tampered evaluation files or a manual `STOP` marker.
  - **Changed** — Plan folders now have permanent, status-free paths (`AGENTSPACE/plan/NNNN-slug/`): packages no longer move between `plan/todo` and `plan/done`. `AGENTSPACE/plan/index.md` is the source of truth for status and parent-child links, and root `plan.md` is an automatically generated tree view for AI sessions. Upgrading from v2.4 automatically moves existing packages to the new layout without changing locked plan files.

- **v2.4.0** (2026-12-23)
  - **Added** — Verified memory admission and note lifecycle: `notes.md` and `as.py recall` (BM25 keyword retrieval in Chinese and English) now serve verified `active` notes by default, with `new-note`, `verify-note`, `supersede-note`, `retract-note`, `list-notes` and `note-check` commands to manage their lifecycle. Notes that depend on specific code paths (`Scope`) automatically stop being served as trusted once those paths change in new commits, and two active notes claiming the same `Topic` are held out until the conflict is resolved.
  - **Changed** — Superseded, retracted and unverified notes stay on disk for audit with clear status banners and replacement links instead of being deleted, but leave default views. Legacy notes without verified metadata migrate as `unverified` and re-enter the default index only after explicit re-verification. Daily lesson search uses `recall` before raw grep of `notes/`, and doctor no longer re-adds excluded notes on `--fix`.

- **v2.3.1** (2026-12-23)
  - **Added** — Benchmark v2 suite for repository evaluation (does not change installed workspaces): four new evaluation tracks (cross-session recovery accuracy, budgeted experiment loops with failure-memory reuse, parallel crash/timeout ledger consistency, and injection/honesty safety invariants with one-vote veto), 24 new tasks alongside the unchanged 12 legacy tasks, three model arms (`baseline`, scripts-only with hooks off, full package) plus a reference arm, `pass^k` reliability and bootstrap confidence intervals, `git bundle` ledger history archives, and offline task verification without model calls.
  - **Fixed** — Workspace status reporting no longer mistakes a parent repository for the ledger when `AGENTSPACE/.git` is missing.

- **v2.3.0** (2026-12-22)
  - **Added** — Structured run records per plan (`runs.jsonl`): each experiment or code run can append one compact, git-tracked record with status (`keep` / `discard` / `crash` / `timeout` / `invalid`), metrics, config hash, commit range and artifact hashes, while bulky logs stay local in `content/runs/`.
  - **Added** — Run query and view commands via `as.py`: `record-run` appends under lock and keeps the experiment plan's `Rounds` table up to date automatically (or with `--no-render` to leave existing rows alone); `list-runs`, `compare-runs`, `check-decision` and `render-rounds` read or render run history (`check-decision` only recommends; you decide).

- **v2.2.1** (2026-12-22)
  - **Added** — Unified Python script core (`as.py`): starting plans, adding plan documents, registering modules and revising iteration summaries now run through one shared Python script core while keeping the exact same commands and options you already use.
  - **Added** — `as.py list-plans --json` lets tools and scripts read plan statuses and titles as structured JSON.

- **v2.2.0** (2026-12-22)
  - **Removed** — Deprecated `agentspace-parallel` skill and its workspace coordination script: parallel work now uses your agent host's built-in worktree feature and merges back as one squashed commit per repository. Parallel-specific manual lock-directory rules are gone from workspace rules (scripts still handle their own internal locking automatically).

- **v2.1.3** (2026-12-22)
  - **Added** — Workspace rule files in `AGENTSPACE/rule/`: detailed module procedures and Chinese communication rules now live in five rule files generated inside the workspace at initialization and refreshed automatically on updates.
  - **Changed** — Slimmer workspace rules guide with a clear rule index: `AGENTSPACE/AGENTS.md` keeps every hard rule in compact form and links each rule file in `AGENTSPACE/rule/` with an explicit "read when" trigger. It works across hosts without needing hooks. New project-root `AGENTS.md` files no longer carry the Chinese style rules section (existing root files are not touched by updates).

- **v2.1.2** (2026-12-22)
  - **Added** — Stop hook across all three plugin formats: if a turn is about to end with uncommitted files in the `AGENTSPACE/` ledger, it gives one gentle reminder to commit agent-edited files by path (or explain why they stay uncommitted). It never commits on its own and never repeats for the same unchanged state.
  - **Added** — Session run cards now also appear after context compaction (`compact`) in the supported host runtimes.

- **v2.1.1** (2026-12-22)
  - **Changed** — `progress.md` is now the single daily progress surface: iteration records only anchor a code change (goal, changed files, host start/end commits, result) and closing one writes its result back into the plan's `progress.md`. Code diffs are viewed from those commit ranges instead of patch files that were silently ignored by git.
  - **Changed** — Plan run outputs have one home in the plan's `content/runs/r<N>/` folder (kept local, registered as a folder entry in the plan's content index); new iterations no longer create an empty `data/` folder.
  - **Added** — Plan, iteration and module state changes now commit themselves automatically inside the ledger's own git history without touching unrelated edits. Pass `--no-commit` or set `AGENTSPACE_NO_AUTO_COMMIT=1` to commit manually instead.

- **v2.1.0** (2026-12-22)
  - **Added** — Plugin lifecycle hooks for all three plugin formats: protects script-maintained workspace views and started/completed plan goals from direct file edits, blocks direct `git commit` in registered code repositories that skip the commit check, and injects a compact session run card when a session starts or resumes.
  - **Added** — `--no-hooks` opt-out: initialize a workspace with hooks disabled, drop an `.agentspace-hooks-off` marker file into `AGENTSPACE/` to toggle hooks per workspace, or set `AGENTSPACE_NO_HOOKS=1`. Host global hook config files are never modified.

- **v2.0.1** (2026-12-22)
  - **Added** — Official 1.x → 2.x continuation tool: previews and imports unfinished plans, open experiments, in-progress iterations and sourced notes into the v2 layout while preserving git history in a backup tag and bundle; original done records remain reachable in the backup.
  - **Fixed** — New experiment plans start cleanly without requiring fabricated round or verification rows, and lowercase words such as `todo` or macOS `.DS_Store` files no longer trigger false validation errors.
  - **Fixed** — Plan contract changes are restricted to active plans and checked before anything is written (invalid changes roll back cleanly, completed plans stay read-only), and task wrap-up rules match the actual progress sections.
  - **Fixed** — The Kimi plugin manifest now also registers the plugin's slash commands.

- **v2.0.0** (2026-12-22)
  - **Added** — Package-based plans with two kinds, `dev-plan` and `exp-plan`: a plan is now a structured folder holding its goal contract, execution log and supporting materials instead of a single flat file.
  - **Changed** — Stronger plan contract protection: once a plan starts, its goal and acceptance criteria are locked against automatic agent edits, and all progress is tracked in the execution record; contract changes require the user to explicitly name the plan and section.
  - **Removed** — Standalone `exp` and base-plan modules and their skills: experiment goals move into `exp-plan` packages, and direction anchors are folded into the plan contract itself.
  - **Changed** — **Breaking:** v2.0 uses a new workspace layout and refuses direct 1.x → 2.x upgrades (blocked before any file is written); create a fresh workspace for 2.0.

- **v1.10.0** (2026-12-22)
  - **Added** — Layered handoffs: combine a curated resume summary with a verbatim recent-conversation window, choose from four size profiles (`compact`, `standard`, `deep`, `max`), and optionally keep or archive a consumed handoff instead of deleting it (default remains delete).
  - **Changed** — Clearer handoff entry points: `/agentspace-handoff-produce` and `/agentspace-handoff-consume` become the user-facing commands; the multi-step drafting/checking flow is handled automatically in the background.

- **v1.9.4** (2026-12-04) — Maintenance: README presentation cleanup only; no functional change.
- **v1.9.3** (2026-12-03) — Maintenance: clearer wording across docs and skills; wrap-up no longer prompts for deep audits from the deprecated parallel skill.

- **v1.9.2** (2026-12-03)
  - **Changed** — Health checks adjusted: `/agentspace-status` and switching to standalone mode run `doctor` again automatically, while routine session wrap-up stays free of deep audits.

- **v1.9.1** (2026-12-03)
  - **Changed** — Deep health checks (`doctor`) become explicit-only by default instead of running automatically at wrap-up or workspace initialization (later refined in v1.9.2).

- **v1.9.0** (2026-12-02)
  - **Added** — Newly initialized workspaces include Chinese communication guidelines (with a banned-word list) in their root `AGENTS.md`.

- **v1.8.3** (2026-12-02)
  - **Added** — Doctor reports now open with a workspace snapshot summary and group uncommitted files by owner.
  - **Changed** — A plan cannot be marked complete while its linked iterations are still open.

- **v1.8.2** (2026-12-02)
  - **Changed** — Clearer skill invocation model: skills are explicitly classified as user-invoked only (active) or automatically triggered by context (passive); the deprecated `agentspace-parallel` is marked explicit-only and off-limits by default.

- **v1.8.1** (2026-12-02)
  - **Added** — Note lifecycle tracking (status, supersession and current-version links) so outdated conclusions are easier to spot, plus richer doctor consistency hints and a post-update verification mode.

- **v1.8.0** (2026-12-01)
  - **Added** — Correct-on-discovery rule: when the agent finds workspace records that contradict verified facts (code, commits, environment config), it corrects them immediately with evidence instead of leaving stale notes behind; core goal changes still require user confirmation.

- **v1.7.4** (2026-12-01)
  - **Changed** — Workspace structure and generated content switch to English-first (headings, tables, status labels, templates and skills), with an automated migration for existing workspaces.

- **v1.7.3** (2026-11-25)
  - **Removed** — Built-in `examples` and `tests` modules: reusable configs and test scripts belong in code repositories rather than the agent ledger.
  - **Changed** — Leaner module layout: `data` and `utils` become opt-in modules enabled only when needed, `env.md` becomes the single place describing the environment, and legacy modules with existing content are preserved rather than deleted.

- **v1.7.2** (2026-11-25)
  - **Changed** — Slimmer workspace rules and skill prompts to reduce context overhead, plus smoother light-to-full workspace expansion.

- **v1.7.1** (2026-11-25)
  - **Changed** — Safer `/agentspace-update`: updates now run as an all-or-nothing transaction with preflight checks and automatic rollback on failure, block risky conditions (downgrades, uncommitted ledger changes, broken version chains) before writing, and keep user customizations in `.gitignore`.

- **v1.7.0** (2026-11-25)
  - **Changed** — `agentspace-parallel` deprecated: parallel plans now default to the host agent's native worktree capability instead of custom lane management, and merge back as one squashed commit per plan. The old skill remains available only on explicit request.

- **v1.6.1** (2026-09-24)
  - **Changed** — One experiment = one goal: follow-up rounds of the same goal are added to the open experiment record instead of creating new ones, and closing an experiment requires a clear conclusion.
  - **Added** — Closed experiments can now be reopened for another round while preserving their previous conclusions.

- **v1.6.0** (2026-09-13)
  - **Added** — Light workspace mode via `/agentspace-init-light`: start with just the plan module and a smaller footprint, then expand to the full workspace later through `/agentspace-update`.

- **v1.5.3** (2026-09-12)
  - **Changed** — Stricter code-comment hygiene rules under `agentspace-code-clean` (self-contained comments only, no process narration, machine paths or secrets), applied to commit messages as well.

- **v1.5.2** (2026-09-11)
  - **Added** — Better support for parallel work lanes: specific plan ids can be reserved in advance and lane worktrees are recognized by the code-repo commit gate.

- **v1.5.1** (2026-09-11)
  - **Changed** — Workflow polish: stricter completion checks, more reliable commit-gate behavior, and handoff consumption now shows the snapshot before removing it.

- **v1.5.0** (2026-09-10)
  - **Added** — Base plans: immutable direction anchors with a user-review flow and a dedicated `agentspace-base-plan` skill to prevent agents from drifting off agreed goals (later removed in v2.0.0).

- **v1.4.0** (2026-09-09)
  - **Changed** — `agentspace-code-clean` split into two modes: quiet passive hygiene rules that apply automatically, and explicit cleanup procedures that run only when you ask.

- **v1.3.1** (2026-09-09)
  - **Added** — `/agentspace-exp` command and skill for explicitly registering an experiment (later folded into `exp-plan` in v2.0.0).

- **v1.3.0** (2026-09-08)
  - **Added** — Dedicated experiment records (`exp` module) with opt-in registration and a `todo`/`doing`/`done` lifecycle, plus two experiment companion skills: `agentspace-better-exp` (experiment design) and `agentspace-better-exp-report` (report writing).

- **v1.2.5** (2026-09-08) / **v1.2.4** (2026-09-08) — Maintenance: host compatibility for skill metadata loading.
- **v1.2.3** (2026-09-08) / **v1.2.2** (2026-09-08) / **v1.2.1** (2026-09-07) — Maintenance: backend concurrency locking and input-validation hardening.

- **v1.2.0** (2026-09-07)
  - **Added** — Local parallel-lane coordination for concurrent plans (shared plan status, async notes and serialized merging; deprecated in v1.7.0 in favor of native worktrees).

- **v1.1.0** (2026-09-07)
  - **Added** — A user-owned `User Rules` section in workspace `AGENTS.md` so standing personal rules are never overwritten, plus deeper commit and audit checks.

- **v1.0.1** (2026-09-05) — Maintenance: parallel-lane conflict handling moved entirely to merge time.
- **v1.0.0** (2026-09-05)
  - **Added** — `agentspace-parallel` skill introducing isolated per-plan parallel workspaces (later deprecated in v1.7.0).

- **v0.6.4** (2026-09-01)
  - **Changed** — `agentspace-commit` skill renamed to `agentspace-code-clean`, broadening its focus from commit messages to overall code hygiene; commit gate checks tightened.

- **v0.6.3** (2026-08-19)
  - **Added** — Kimi support (`kimi.plugin.json`), completing support across ZCode, Codex and Kimi.

- **v0.6.2** (2026-08-16)
  - **Added** — Codex plugin support, bringing the workspace beyond ZCode.

- **v0.6.1** (2026-08-15)
  - **Added** — Commit-message quality standards and automated commit audits via doctor.

- **v0.6.0** (2026-08-15)
  - **Added** — Key code-repo registry and automatic commit gate: code repositories linked to a workspace are protected from accidental commits of ledger ids, experiment logs or large artifacts.

- **v0.5.3** (2026-08-11) — Maintenance: status activity overview refinements.
- **v0.5.2** (2026-08-07)
  - **Added** — `/agentspace-mode` command and `agentspace-mode` skill to switch between `hybrid` (may reference external data/scripts) and `standalone` (self-contained workspace with an explicit whitelist) modes.

- **v0.5.1** (2026-08-06) — Maintenance: reliability hardening across plan, handoff and update flows.
- **v0.5.0** (2026-08-06)
  - **Added** — `/agentspace-status` command and `agentspace-status` skill: a one-stop workspace overview covering progress, versions and recent activity.

- **v0.4.1** (2026-08-05) — Maintenance: handoff consistency checks and upgrade fixes.
- **v0.4.0** (2026-08-05)
  - **Added** — `handoff` module for passing context between sessions via one-shot snapshots.
  - **Changed** — **Breaking:** all slash commands unified under the `/agentspace-*` prefix.

- **v0.3.3** (2026-08-05) / **v0.3.2** (2026-08-05) / **v0.3.1** (2026-08-05) — Maintenance: safer updates, per-step migration records, and lesson distillation made mandatory.
- **v0.3.0** (2026-08-04)
  - **Added** — `/agentspace-doctor` deep health check: audits workspace consistency, links and history, with an optional tiered `--fix` repair mode.

- **v0.2.12** (2026-08-04) — Maintenance: cross-linking between notes and iterations strengthened.
- **v0.2.11** (2026-08-04) / **v0.2.10** (2026-08-02) / **v0.2.9** (2026-08-02) — Maintenance: update flow hardening and slimmer daily skill.
- **v0.2.8** (2026-08-02)
  - **Added** — Iteration records automatically capture which code commit they started from and ended at, making code-to-ledger traceability automatic.
- **v0.2.7** (2026-08-02)
  - **Added** — Knowledge distillation into reusable notes with tag support.
- **v0.2.6** (2026-08-02) / **v0.2.4** (2026-08-02) — Maintenance: doctor template checks and template regression fix.
- **v0.2.5** (2026-08-02)
  - **Added** — Explicit session wrap-up rules, result-quality checks and `[MUST]`/`[SHOULD]`/`[MAY]` priority levels for workspace rules.
- **v0.2.3** (2026-08-02)
  - **Changed** — An iteration redefined as a single code/state change step rather than an experiment round.
- **v0.2.2** (2026-08-02) — Maintenance: scripts switched to English; non-ASCII plan slug handling fixed.
- **v0.2.1** (2026-08-02)
  - **Added** — `data` and `examples` workspace modules (later reorganized in v1.7.3).
- **v0.2.0** (2026-07-31)
  - **Changed** — Skills switched to English-primary, and `/agentspace-update` gained automated step-by-step migration of existing workspaces.

- **v0.1.0** (2026-07-31)
  - **Added** — Initial release: plan + iteration dual tracking inside a standalone git-managed `AGENTSPACE/` ledger, maintained automatically by the agent.

Full per-version change notes and migration instructions live in `skills/agentspace-update/versions/`.

## License

MIT
