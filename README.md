# AGENTSPACE

[Chinese documentation](README.zh-CN.md)

A cross-platform plugin that gives experiment/iteration-driven projects a git-managed agent workspace. It records what you plan, what changed, what you measured and what you learned, and keeps that record separate from your code repositories.

How it works:

- **Delivery** — every feature is an agent skill under `skills/`. ZCode additionally gets thin `/agentspace-*` command wrappers. A skill is a packaged instruction set the host agent loads and follows.
- **Full workspace** — `/agentspace-init` (or the `agentspace-init` skill on platforms without commands) creates `AGENTSPACE/` as an independent git repo plus a root `AGENTS.md` guide. The full workspace contains the plan, iterations, exp, notes, env and handoff modules, plus the register for project-specific modules.
- **Light workspace** — `/agentspace-init-light` creates the plan module only. `/agentspace-update` expands it to the full shape later.
- **Ongoing work** — the agent maintains workspace state in sessions involving experiments, code changes or project iteration, and commits at milestones.

A light workspace ships the complete `scripts/` + `templates/` set but only the plan module:

- **Module** — `plan.md` + `plan/`, including the full base-plan lifecycle.
- **Refusals** — module-bound transition scripts (iterations, exp, register, handoff) exit with an expansion hint.
- **Growth** — `/agentspace-update` expands it to the full workspace and preserves plans and user content.

## Core Concepts

- **The workspace is a ledger.** `AGENTSPACE/` is an independent git repo inside your project. "The ledger" in this README means that repo and the records in it.
- **Plan → Iteration is strictly one-to-many.** A task becomes one or more plans with a globally incrementing, never reused index. Each iteration is one code/state change step and belongs to exactly one plan.
- **Base plans are immutable direction anchors.** A direction spanning many plans is anchored once in `plan/base/` under a separate `base:NNNN` counter. Derived plans declare `--base NNNN` lineage. After user review the file is checksum-frozen, and drift from the anchor becomes an explicit user decision.
- **Entry files are views. The filesystem is the source of truth.** `plan.md` keeps Todo plus the latest 10 Done. `iterations.md` keeps in-progress plus the latest 10 completed. Full history lives in `plan/index.md` and `iterations/index.md`. Only `AGENTSPACE/scripts/` writes indexes.
- **Modules decide where content goes.** Plan, iterations, exp, notes, env and handoff are created by default. `data/` and `utils/` are enabled on demand. A project-specific module is a self-defined `<name>.md` + `<name>/` pair registered in `register.md`.
- **Creation needs your confirmation.** The agent proposes plans, iterations and experiment enrollment; it creates them only after you agree. A simple change gets neither a plan nor an iteration.
- **Content documents are authored by the agent.** Plan docs, iteration readmes and notes use the `templates/` scaffolds.
- **Experiment data stays local.** `iteration_NNNN/data/` and `exp/exp_data/` are gitignored regardless of size.
- **Two workspace modes.** Hybrid (default) lets the workspace reference data and scripts outside `AGENTSPACE/` as-is. Standalone requires everything the workspace runs on to live inside `AGENTSPACE/`; an external reference is either copied in or exempted through `.agentspace-whitelist`. Switch with `/agentspace-mode`.
- **Milestone commits.** The workspace commits after each significant state change: a plan, iteration, exp or base-plan transition, a module registration, a note, or an environment change. The agent tells you when it commits.
- **Commit discipline applies to key code repos.** Key repos are registered in `.agentspace-repos` with user confirmation. Every commit must pass the `commit-check.sh` gate, so bookkeeping ids and experiment artifacts never leak into code repos.

## Workspace Structure

```
<project>/
├── AGENTS.md                  # Root guide: project overview + env + key repos + when-to-read rules
├── worktrees/  .locks/        # worktrees = deprecated parallel lanes; .locks/ = coordination locks (created on demand, gitignored)
└── AGENTSPACE/                # Independent git repo
    ├── AGENTS.md              # Core entry (English): layout / modules / reading rules / discipline
    ├── plan.md                # Entry: Todo + Done (latest 10) + Base anchors
    ├── plan/{index.md, todo/, done/, base/}   # base/ = immutable direction anchors
    ├── iterations.md          # Entry: in-progress + latest completed (10)
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}  # latest = symlink to the newest iteration
    ├── exp.md                 # Entry: Todo + Doing + latest completed (10) — one exp = one goal (opt-in enrollment, follow-up rounds fold in, closed goals reopen)
    ├── exp/{index.md, todo/, doing/, done/}   # Manual lifecycle — index links plans/iterations/commits/configs
    ├── exp/exp_data/exp_NNNN/ # Complete local-only experiment record (full logs, gitignored, linked-iteration data copied here)
    ├── exp/exp_spec/exp_NNNN/ # Tracked experiment configs (the config contract for each exp)
    ├── env.md                 # Experiment environment (container / conda / GPU / dependencies) — the single source of truth
    ├── data.md + data/        # On demand: shared inputs (training sets / model weights / symlinks, gitignored)
    ├── utils.md + utils/      # On demand: reusable tools (plotting / machine status / log analysis...)
    ├── notes.md + notes/      # Persistent knowledge (with source evidence)
    ├── register.md            # On-demand module registry (project-specific extensions)
    ├── handoff/               # One-shot session handoffs (index.md committed, handoff_*.md disposable and gitignored)
    ├── .agentspace-version.json       # Workspace version tracking
    ├── .agentspace-architecture.json  # Current architecture snapshot
    ├── .agentspace-repos              # Key code-repo registry (written only by scripts/repos.sh)
    ├── .agentspace-whitelist          # External-dependency whitelist (standalone mode)
    ├── .agentspace-parallel-workspace.txt  # Deprecated parallel-workspace coordination table (doing/test/merge + sticky notes, created on demand, gitignored)
    ├── templates/  scripts/  .gitignore
```

## Installation

The plugin runs inside a supported host agent: ZCode, Codex or Kimi. Each host has its own manifest (`.zcode-plugin/plugin.json`, `.codex-plugin/plugin.json`, `kimi.plugin.json`) and a marketplace listing.

Install it through the host's plugin mechanism, from the marketplace or from this repository, then enable it. Installation is always performed by the user.

Requirements: `bash` and `python3` on the machine. The workspace scripts are bash; `python3` powers the doctor checks, the base-plan checksums and several index maintenance scripts.

## Quick Start

1. Install and enable the plugin, then open your project in the host agent.
2. Run `/agentspace-init` (on hosts without commands, ask the agent to run the `agentspace-init` skill). It creates `AGENTSPACE/`, makes its first commit and writes the root `AGENTS.md`, after asking about the project goal, the environment and the key code repos.
3. Work as usual. The `agentspace` skill keeps plans, iterations and experiments current and commits the workspace at milestones. `/agentspace-status` shows the overview; the scripts in [Usage](#usage) perform individual transitions by hand.

## Usage

### Skills (all platforms)

Skills are the functional delivery unit and behave identically on every supported platform. Each entry below states its trigger:

- **Automatic** — the agent loads the skill when the session matches its trigger.
- **Explicit-only** — the skill runs only when you name it or run its command.
- **Situational** — the agent loads or offers the skill when the conversation matches a narrower trigger, such as a base-plan request or an experiment mention.

The class model and description budgets live in [skills/SKILL-TAXONOMY.md](skills/SKILL-TAXONOMY.md).

The skills:

- **`agentspace`** — automatic in project sessions. Daily workspace management in sessions involving experiments, code changes or iteration. It stays out of project-unrelated chat.
- **`agentspace-init`** — explicit only. Initializes the workspace. This is the only initialization entry; when the workspace already exists it reports status instead of re-creating it.
- **`agentspace-init-light`** — explicit only. Initializes a light workspace with the plan module only. Iterations, exp and the other modules are not created, and `/agentspace-update` expands it later.
- **`agentspace-update`** — explicit only. Migrates the workspace to the current plugin version. Conservative by default; `--force` skips the plan confirmation.
- **`agentspace-doctor`** — explicit only. Deep health check: deterministic consistency, `--minor` per-file review, `--major` cross-history audit and `--fix` tiered repairs.
- **`agentspace-status`** — explicit only. Status workbench: project overview, current state and non-blocking warnings.
- **`agentspace-mode`** — explicit only. Switches the workspace mode and manages the dependency whitelist. Hybrid (default) allows references outside `AGENTSPACE/` as-is; standalone requires everything the workspace runs on to live inside `AGENTSPACE/`, with external references copied in or whitelisted.
- **`agentspace-handoff`** — explicit only. Layered 12–30k context checkpoint (default deep 24k): the user invokes `/agentspace-handoff-produce` (or the skill by name where commands are unavailable); the skill runs the extractor/lifecycle internally and writes the structured session summary (evolution line, decisions, dead ends, state, verification) plus a budgeted recent transcript window. Start a new session and consume with `/agentspace-handoff-consume`; no platform compact. Works standalone (`.handoff/`) or inside an AGENTSPACE workspace.
- **`agentspace-base-plan`** — situational: the user asks for a base plan or a direction anchor. Immutable direction anchors in `plan/base/`, with a separate counter and `--base NNNN` lineage. It holds the review gate: the draft is written, the session ends, and the user comments on the file. Activation pins a checksum and freezes the file, and doctor audits it.
- **`agentspace-exp`** — explicit via `/agentspace-exp`, situational on an experiment mention. Experiment records: one exp = one goal holding a group of rounds. It holds the enrollment gate: opt-in, new goals only, and routine correctness-verification runs are not enrolled by default. Follow-up rounds fold into the open exp, and a closed goal reopens through `reopen-exp.sh`. Design alignment is delegated to `agentspace-better-exp`, reports to `agentspace-better-exp-report`.
- **`agentspace-code-clean`** — passive default before every commit in a registered key repo, with an explicit-only active level. Two-level hygiene: `SKILL.md` carries the default rule layer (commit gate, comment MUSTs, commit-text rules), and `CLEANUP.md` carries the post-processing procedures (clean past code/comments over any range, rewrite commit messages, rebuild history safely).
- **`agentspace-parallel`** — **deprecated (v1.7.0)**, kept for compatibility with bug fixes only. Local parallel workspaces with a pull-request-like merge-back. Parallel plans default to the host's native worktree feature, and this skill is used only on explicit request or when native worktrees are unsuitable.
- **`agentspace-better-exp`** — situational: after the user opts into recording an experiment. Pre-launch experiment-design interrogation across five axes: scope, baseline/control fairness, measurement accuracy, data completeness, reproducibility/stopping. One question at a time, each with a recommended answer.
- **`agentspace-better-exp-report`** — situational: writing a report, summary or figures from recorded experiment data. Figure and prose standards: reuse project plotting tools, colorblind-safe palette, error bars with stated n. Self-containment is the core prose rule: the report must read on its own without the session that produced it.

### Commands (ZCode convenience)

On ZCode, the common explicit workflows have slash commands. Each command delegates to the skill named in its `skills:` frontmatter. On platforms without slash commands, ask the agent directly, for example: "run the agentspace-doctor skill with --minor".

```text
/agentspace-init                                # initialize          (skill agentspace-init)
/agentspace-init-light                          # initialize light: plan module only (skill agentspace-init-light)
/agentspace-update [--force]                    # migrate workspace   (skill agentspace-update)
/agentspace-doctor [--minor | --major] [--fix]  # deep health check   (skill agentspace-doctor)
/agentspace-status                              # status workbench    (skill agentspace-status)
/agentspace-mode                                # mode control        (skill agentspace-mode)
/agentspace-exp [title]                         # record an experiment: enrollment gate + lifecycle (skill agentspace-exp)
/agentspace-handoff-produce [--name <name>] [--description <text>]  # context checkpoint (skill agentspace-handoff)
/agentspace-handoff-consume [--name <name>] [--keep | --archive]   # new session start (skill agentspace-handoff)
```

After initialization, the agent uses these scripts. You can run the same commands yourself:

```bash
AGENTSPACE/scripts/new-plan.sh "baseline reproduction"
AGENTSPACE/scripts/new-iteration.sh 1 "run training pipeline"
AGENTSPACE/scripts/close-iteration.sh 1 "acc=0.91, target met"
AGENTSPACE/scripts/complete-plan.sh 1 done "reproduction successful"
AGENTSPACE/scripts/new-exp.sh "latency benchmark" --plan 1 --iteration 1     # opt-in experiment record (configs → exp/exp_spec/), one exp = one goal
AGENTSPACE/scripts/complete-exp.sh 1 done "baseline 42ms vs optimized 31ms" --commit "myrepo@a1b2c3d"
AGENTSPACE/scripts/reopen-exp.sh 1 "late follow-up"                          # a closed goal takes follow-up rounds by reopening, never a new exp
AGENTSPACE/scripts/status.sh [plugin-version]   # status summary (the version is optional, pass it to see drift)
AGENTSPACE/scripts/doctor.sh                    # consistency check / repair
```

- **Plan titles** must yield a compliant filename slug: lowercase English words, digits and single hyphens only. Spaces become hyphens. Titles with CJK, uppercase or punctuation are refused before anything is written and never consume an id. Iteration titles are free-form.
- **Handoffs** are command-driven (or skill-driven where commands are unavailable): the user invokes `/agentspace-handoff-produce` whenever they want a compressed checkpoint; the skill runs the extractor/lifecycle internally, names the snapshot semantically (conflicts are refused, never auto-renamed), fills the 12–30k layered file and writes the index after check/finalize. They work in any session, with or without in-progress plans, and standalone in `./.handoff/` outside AGENTSPACE. After produce, start a new session and consume with `/agentspace-handoff-consume`; do not use platform compact. Doctor audits residue consistency and reports staleness (unconsumed for more than 7 days) without deleting anything. `AGENTSPACE/scripts/status.sh` lists pending handoffs. Consume reads first; default deletes, `--keep` preserves both file and row, `--archive` moves the file to `handoff/archive/` and removes the row.

## Key Code Repos & Commit Discipline

Experiment projects typically have one or more key code repos alongside the workspace. AGENTSPACE keeps the code repos clean while all bookkeeping stays in the workspace:

- **Registry** — key repos are registered in `AGENTSPACE/.agentspace-repos`, one path per line (project-root-relative, or absolute outside the tree). Registration and removal require explicit user confirmation and are written only by `scripts/repos.sh`.
- **Commit gate (MUST)** — before any `git commit` in a registered repo, run `AGENTSPACE/scripts/commit-check.sh <repo-path> "<message>"` and commit only on PASS. The path is the registered repository; a worktree of it (from the deprecated parallel skill) is recognized through its main checkout. The gate blocks:
  - bookkeeping ids (`plan:NNNN`, `base:NNNN`, `iteration_NNNN`, `exp_NNNN` and variant spellings) in the message and in added code/comment lines.
  - experiment-output signatures (`events.out.tfevents.*`, top-level `wandb/`, `mlruns/`, `lightning_logs/`).
  - blobs of 50 MB or more.
  - any `AGENTSPACE/` content leaking into the code repo.
  Blocked experiment output is moved into the iteration's `data/`, not deleted.
- **Commit-text quality** — the title is a one-line description of the actual change. No experiment/run identifiers and no bookkeeping narrative. Attribution lives in the iteration readme (host start/end commit SHAs), never in the code repo.
- **Code hygiene (built-in)** — code, comments and commit text in registered repos follow the `agentspace-code-clean` rules by default. The comment MUSTs ban feedback-driven or context-missing residue, redundancy, test-instance citations, process narration, machine fingerprints and secrets. Cleaning up past code or history runs only on the user's explicit request, per the CLEANUP procedures.
- **Ex-post audit** — `scripts/doctor.sh` audits key-repo registry consistency and recent commit discipline, and `/agentspace-doctor` reports violations. Both are report-only, and history is never rewritten automatically.

## Plugin Structure

```
.zcode-plugin/plugin.json         # ZCode manifest
.codex-plugin/plugin.json         # Codex manifest
kimi.plugin.json                  # Kimi manifest
marketplace.json                  # Marketplace listing
.agents/plugins/marketplace.json    # Agents-plugin marketplace listing
icons/icon.png                    # Marketplace icon
commands/                         # ZCode slash commands (thin wrappers delegating via skills: frontmatter)
├── agentspace-init.md
├── agentspace-init-light.md
├── agentspace-update.md
├── agentspace-doctor.md
├── agentspace-status.md
├── agentspace-mode.md
├── agentspace-exp.md
├── agentspace-handoff-produce.md
└── agentspace-handoff-consume.md
skills/                           # The functional unit, portable across platforms
├── agentspace/                   # Daily management (automatic, project-scoped)
├── agentspace-init/              # Initialization (explicit only) + init script + all template assets
├── agentspace-init-light/        # Light initialization (explicit only), plan module only + init script + light assets
├── agentspace-update/            # Update/migration (explicit only) + version archives + DEVELOPMENT.md
├── agentspace-doctor/            # Deep audit (explicit only)
├── agentspace-status/            # Status workbench (explicit only)
├── agentspace-mode/              # Mode control (explicit only)
├── agentspace-handoff/           # Session handoffs (explicit only)
├── agentspace-exp/               # Experiment records: enrollment gate + lifecycle (trigger, command /agentspace-exp)
├── agentspace-code-clean/        # Two-level hygiene for registered key repos: passive rules in SKILL.md + explicit-only CLEANUP procedures
├── agentspace-parallel/          # Local parallel workspaces with a pull-request-like merge-back (deprecated since v1.7.0)
├── agentspace-better-exp/        # Experiment-design interrogation (situational)
└── agentspace-better-exp-report/ # Experiment report/figure writing guidance (situational)
tests/  self-test.sh  verify-release.sh  rehearse-update.sh  new-version.sh  push-retry.sh   # Release tooling (repo-side, not part of the plugin)
benchmark/                                                                                  # Release-line benchmark: long-horizon tasks, baseline vs AGENTSPACE (repo-side)
```

## Version Management

- **Archive** — every plugin version stores a `CHANGELOG.md` + `architecture.json` under `skills/agentspace-update/versions/`, and `/agentspace-update` migrates workspaces from these archives.
- **Preflight** — a read-only script refuses to run unless the workspace (ledger) is clean, is its own git repo, and its version is not newer than the plugin's. Nothing is written on refusal.
- **Apply** — deterministic scripts replace plugin-managed files, sync `AGENTS.md` and verify the result.
- **Atomicity** — a failure at any step rolls the workspace back.
- **Modes** — conservative (default) confirms the plan before touching anything, and `--force` skips that confirmation.

See `skills/agentspace-update/DEVELOPMENT.md` for the contributor guide on adding new versions.

## Release History

- **v1.10.0** (2026-12-22)
  - Added: handoffs become layered context checkpoints with curated resume sections, a mechanically extracted recent transcript window, four token profiles (compact, standard, deep, max), draft/check/finalize gates and optional `--keep`/`--archive` consumption (default deletes).
  - Changed: `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or the skill by name where commands are unavailable) are the user-facing entries, with the extractor and lifecycle kept internal and standalone `.handoff/` support.
  - Changed: the deployed handoff script, template, lib helpers and `.gitignore` move to the layered format; doctor and resume guidance are updated on the plugin side.
  - Added: a development-only handoff benchmark track and a report-only benchmark note in the release gate.
- **v1.9.4** (2026-12-04)
  - Changed: both READMEs are restructured around lists, and the skill table becomes a definition list.
  - Changed: semicolon-joined prose becomes bullet lists wherever the items are enumerable, including the commit-gate blockers and the version-management flow.
  - Changed: release-history entries are condensed to one sentence per changed, added, removed or fixed point, with no usage instructions.
- **v1.9.3** (2026-12-03)
  - Changed: the core docs, active skill bodies, workspace AGENTS.md editions, two templates and two command docs are rewritten at sentence level, and history/process residue is removed.
  - Changed: compressed semicolon sentences are split into whole sentences, and intentional list separators stay.
  - Fixed: the deprecated parallel skill no longer mandates doctor at wrap-up.
  - Fixed: the code-clean example address is a documentation-range address.
- **v1.9.2** (2026-12-03)
  - Changed: `status.sh` and `mode --standalone` run doctor as part of their own checks again.
  - Changed: the workspace AGENTS.md editions no longer list doctor as a fixed step, and deeper audits stay explicit.
  - Added: `t59` pins the status/mode versus explicit-only boundary.
- **v1.9.1** (2026-12-03)
  - Changed: doctor becomes explicit-only, and the wrap-up rule, `status.sh`, `mode --standalone` and both init scripts stop running it.
  - Changed: the workspace AGENTS.md editions, the doctor skill and script error messages state the new rule.
  - Changed: the only remaining script-level calls sit inside the explicit `/agentspace-update` transaction.
  - Added: `t59` proves status and mode never reach the script.
- **v1.9.0** (2026-12-02)
  - Added: the root `AGENTS.md` installed by `/agentspace-init` and `/agentspace-init-light` ends with the `## 中文场景沟通` section and its `### 禁词表` subheading.
  - Changed: both root templates share the section, and the root-template budget rises to 6144 bytes.
  - Added: `t58` pins the section position and both init paths.
- **v1.8.3** (2026-12-02)
  - Added: doctor prints a snapshot header (HEAD, dirty-set hash, timestamp) and groups dirty files by owner.
  - Changed: the external-reference scan prunes `exp/exp_data/`, `data/` and `iterations/*/data/`, and `--data-links` aggregates absolute data symlinks by area.
  - Changed: `complete-plan` refuses while a linked iteration is in progress.
  - Fixed: `mode --list` ignores blank lines, and base-plan and register-module transitions carry commit hints.
  - Changed: the changelog maps the audit's adopted, already-covered and declined items.
- **v1.8.2** (2026-12-02)
  - Added: `skills/SKILL-TAXONOMY.md` classifies all 14 skills as active (explicit-only, at most 256 characters) or passive (auto-triggered, at most 1024 characters).
  - Changed: active descriptions use the xskills fixed opening plus one identity line, and passive descriptions carry the trigger context.
  - Changed: the deprecated `agentspace-parallel` is active with the minimal label `Explicit-only: deprecated — absolutely forbidden to use.`
  - Added: `verify-release [17]` and `t56` enforce the openings and budgets.
  - Fixed: `revise-iteration.sh` and doctor read the wrong index columns.
- **v1.8.1** (2026-12-02)
  - Changed: the 1.6.1 → 1.8.1 chain works with kept modules, and `retire-module` / `register-module` resolve the legacy registry heading.
  - Changed: index links are file-relative, with `normalize-index` / `fix-plan-index` migrations.
  - Added: `update-verify --current` for post-update audits.
  - Changed: the correction rule gains a `revise-iteration` path and three explicit tiers.
  - Added: doctor hints for content links, data artifacts, plan lifecycle and note Status/Current/index consistency.
  - Added: notes Status/Supersedes/Current fields plus `notes-migrate` / `refresh-note-index`.
  - Fixed: plan/run-log schema targets match the templates, the light-edition guard cannot be bypassed by a hand-created directory, and status, exp-report language and doc drift are fixed.
- **v1.8.0** (2026-12-01)
  - Added: a record contradicted by verified facts (code, commits, `env.md`, current indexes) is corrected or deleted on discovery, with a `corrected:` line naming the evidence.
  - Changed: corrections are milestone-committed, and there is no closing gate.
  - Changed: active `plan/base/` files stay untouched and are reported, and plan-document statements and user rules need the user's confirmation.
  - Added: doctor reports an evidence-less correction line as a hint.
- **v1.7.4** (2026-12-01)
  - Changed: every shipped artifact except the `.zh-CN` editions is English, including workspace scripts, templates, entry views, index tables, skills, commands, README and DEVELOPMENT.
  - Changed: the structural schema is English, covering section headings, table columns, status words and placeholder comments.
  - Added: an idempotent `rename-schema` verb migrates existing workspaces under a permanent old → new mapping table.
  - Changed: `plan/base/` stays immutable, and reference integrity is verified after migration.
  - Changed: `.gitignore` uses an English user-region marker, and `replace` still recognizes the old marker and preserves the user region.
- **v1.7.3** (2026-11-25)
  - Removed: examples and tests leave the built-in set, and reusable configs and test scripts live with the code.
  - Changed: `env.md` becomes the single source of truth for the experiment environment.
  - Changed: `data` and `utils` become on-demand modules behind `optional-module.sh enable|disable`.
  - Changed: enrolled experiments' configs move to `exp/exp_spec/`.
  - Added: `seed` and `retire-module` verbs, a reference census, an old → new mapping table and zero-new-broken-link verification.
  - Changed: a module that holds content is kept and registered instead of deleted, and base plans are never rewritten.
  - Changed: the module section becomes a placement decision table, the iteration readme template gains a run-record table with `data/runs/r<N>/`, and doctor gains report-only organization hints.
- **v1.7.2** (2026-11-25)
  - Changed: both workspace AGENTS.md editions are rewritten in English and simplified (full 18,332 → 12,070 bytes, light 10,251 → 8,382), with every rule kept.
  - Added: `sync-agents-md` migrates AGENTS.md through managed-heading aliases, with one line covering both editions.
  - Changed: light-workspace expansion is complete, `expand-light` creates the iterations index, and the verifier refuses a surviving light block.
  - Changed: the daily skill shrinks 118 → 69 lines and descriptions 7,714 → 5,252 characters, and a context-budget gate is added.
  - Changed: milestone commits stage explicit paths, and eight inline row rewrites collapse into `as_set_row_cells`.
  - Added: `t45` / `t46`, and rehearsal covers a marked-up workspace plus a light → full path.
- **v1.7.1** (2026-11-25)
  - Added: four update scripts carry the deterministic steps: `update-preflight.sh`, `update-assets.sh`, `update-verify.sh` and an explicit-root `update-version.sh`.
  - Changed: updates are atomic, refusal happens at plan confirmation, and any failure rolls the workspace back.
  - Changed: a downgrade, a dirty ledger, a ledger without its own git repo, a symlinked managed path or an archive-chain gap blocks before any write.
  - Changed: `.gitignore` splits into a plugin-managed region and a workspace region that survives updates.
  - Changed: AGENTS.md migrations become a baseline sync, and the update skill EN/zh editions are aligned.
  - Added: `t42` / `t43` / `t44`.
- **v1.7.0** (2026-11-25)
  - Changed: `agentspace-parallel` is deprecated and kept fix-only, and parallel plans default to the host agent's native worktree feature.
  - Changed: the skill is used only on explicit request or when native worktrees are unsuitable.
  - Changed: the workspace AGENTS.md parallel-workspace rule carries the native-worktree defaults, including merge-back as one squash commit per repo per plan.
  - Changed: the skill description and body carry the deprecation gate in both languages, and plan/iteration templates no longer point at the skill.
  - Added: `t41`.
- **v1.6.1** (2026-09-24)
  - Changed: one exp = one goal holding a group of experiment rounds, where new goals go through the enrollment gate and follow-up rounds fold into the open exp.
  - Added: `reopen-exp.sh` reopens a closed goal (done → doing) and preserves the previous conclusion in the manual's log.
  - Changed: `complete-exp` closes only when the goal has a conclusion.
  - Fixed: `as_remove_row_section` matches section headings literally, so parenthesised names no longer fail silently.
  - Added: `t40`, with bilingual skills, AGENTS.md assets and READMEs synced.
- **v1.6.0** (2026-09-13)
  - Added: skill `agentspace-init-light` and command `/agentspace-init-light` for a plan-only light workspace.
  - Added: `lib.sh as_require_module` makes module-bound scripts refuse with an expansion hint.
  - Changed: `complete-plan` adapts its closing hint when the notes module is absent.
  - Changed: the update flow gains the light → full expansion contract.
  - Added: release gate [15] checks the init-light asset contract.
- **v1.5.3** (2026-09-12)
  - Changed: comments must be self-contained in the current code, and feedback-driven or context-missing comments are banned.
  - Changed: the four-way tier bullet splits into individual MUSTs, and process narration moves from WARN to MUST.
  - Added: a MUST bans machine fingerprints (IPs, hostnames, user paths) and secrets.
  - Changed: comment rules bind commit text, and SKILL descriptions slim to a must-read-this-file directive.
- **v1.5.2** (2026-09-11)
  - Added: `new-plan.sh --claim NNNN` atomically reserves a specific id for concurrent lanes.
  - Changed: the commit gate recognizes a lane worktree of a registered repo through its main checkout.
  - Added: `parallel-workspace.sh --worktree` builds the canonical lane layout.
  - Fixed: `--recv` no longer echoes own broadcasts, and doctor [0] names active lanes when the ledger is dirty.
- **v1.5.1** (2026-09-11)
  - Changed: results gates read section content instead of template-comment presence.
  - Changed: transition scripts print the exact milestone-commit path list.
  - Changed: the commit gate refuses empty staging and gains `--commit`.
  - Changed: handoff consume dumps the snapshot before destroying it.
- **v1.5.0** (2026-09-10)
  - Added: base plans as immutable direction anchors under `plan/base/`, with a separate `base:NNNN` counter and `--base NNNN` lineage.
  - Added: three lifecycle scripts, a checksum-pinned activation freeze, doctor [17] immutability audit and a commit-gate ban on base ids.
  - Added: the 13th skill `agentspace-base-plan`, which holds the user-review flow.
- **v1.4.0** (2026-09-09)
  - Changed: `agentspace-code-clean` becomes two-level, with a passive rule layer in SKILL.md and an explicit-only CLEANUP.md.
  - Added: code hygiene is a built-in AGENTS.md rule.
  - Changed: the changelog and README follow the merged commit-text focus rules.
- **v1.3.1** (2026-09-09)
  - Added: `/agentspace-exp` command and trigger skill.
  - Changed: the better-exp-report prose rule becomes a community-default test.
  - Changed: both READMEs use one-line skill and release summaries, and the release-gate description cap tightens to 1,000 characters.
- **v1.3.0** (2026-09-08)
  - Added: experiment records (exp module) with opt-in enrollment, a manual todo/doing/done lifecycle and three scripts.
  - Added: mandatory configs in `examples/exp_spec/`, local-only records in `exp_data/`, a commit-gate ban on exp ids and doctor [16] consistency.
  - Added: skills `agentspace-better-exp` and `agentspace-better-exp-report`.
- **v1.2.5** (2026-09-08)
  - Changed: the `agentspace-code-clean` English description shrinks 1,094 → 890 characters to fit the host's 1,024-character cap.
- **v1.2.4** (2026-09-08)
  - Fixed: three descriptions contained a colon-space sequence that broke PyYAML hosts.
  - Added: the release gate parses frontmatter as real YAML.
- **v1.2.3** (2026-09-08)
  - Fixed: `parallel-workspace.sh` gains a GNU date fallback, refuses trailing backslashes and re-stamps MERGELOCK idempotently.
- **v1.2.2** (2026-09-08)
  - Changed: `as_lock` gains a bounded acquire wait, a placeholder pid and a pid-reuse mtime grace.
- **v1.2.1** (2026-09-07)
  - Changed: `new-plan` refuses a non-compliant slug before any write and never consumes an id.
- **v1.2.0** (2026-09-07)
  - Added: `parallel-workspace.sh` shared plan-state table, async sticky notes, one file lock and an exclusive merge slot with 15-minute stale takeover.
- **v1.1.0** (2026-09-07)
  - Added: AGENTS.md user-rules section and two discipline MUSTs.
  - Added: commit-gate report-only wide-net candidates, doctor `--major` Blocks 6/7 and code-clean batch comment review.
- **v1.0.1** (2026-09-05)
  - Fixed: `agentspace-parallel` change-surface intersections never block admission, and the only blocking point is merge-back.
- **v1.0.0** (2026-09-05)
  - Added: skill `agentspace-parallel` with per-plan lanes and CAS squash merge-back.
  - Fixed: plan/iteration creators lock before allocating an id.
- **v0.6.4** (2026-09-01)
  - Changed: the commit gate extends the bookkeeping-id ban to added diff lines.
  - Changed: the skill is renamed `agentspace-code-clean`.
  - Added: release-tooling self-hosting guards.
- **v0.6.3** (2026-08-19)
  - Added: Kimi-compatible manifest (`kimi.plugin.json`), triple-manifest version sync and release validation.
- **v0.6.2** (2026-08-16)
  - Added: the Codex plugin manifest and release validation.
- **v0.6.1** (2026-08-15)
  - Added: commit-text quality through the gate, the doctor blank-title rule and the `agentspace-commit` quality rubric.
  - Added: doctor's three-dimension commit audit.
- **v0.6.0** (2026-08-15)
  - Added: key code-repo registry (`.agentspace-repos` + `repos.sh`), skill `agentspace-commit`, `commit-check.sh` gate and doctor registry/ex-post audits.
  - Added: the status key-repo section, the init registration step and the standalone whitelist exemption.
- **v0.5.3** (2026-08-11)
  - Changed: status recent activity is split into four parts.
  - Added: a session-entry last-closed anchor, the `/agentspace-status` version gate and third-party verification fixes.
- **v0.5.2** (2026-08-07)
  - Added: `/agentspace-mode` command, workspace mode control (hybrid / standalone), the external-dependency whitelist and the doctor standalone check.
- **v0.5.1** (2026-08-06)
  - Fixed: risk-audit findings across `complete-plan`, doctor guards, handoff consume, update-version writes, Python 3.6 compatibility, atomic index appends, script patterns and status recent activity.
- **v0.5.0** (2026-08-06)
  - Added: `/agentspace-status` command and skill, with `status.sh` rewritten around overview, versions, progress and recent activity.
- **v0.4.1** (2026-08-05)
  - Added: handoff doctor audits (consistency, staleness), the status summary and a replay regression test.
  - Fixed: the cleanup batch, risk-audit findings, bash ecosystem hardening and upgrade-chain gaps.
- **v0.4.0** (2026-08-05)
  - Added: the handoff module for one-shot produce/consume.
  - Changed: command naming unifies on `/agentspace-*` (breaking).
- **v0.3.3** (2026-08-05)
  - Changed: atomic writes are completed, and `--fix` tolerates heading drift and shows failures.
  - Fixed: the update-version anchor is legacy-safe.
- **v0.3.2** (2026-08-05)
  - Changed: lesson distillation becomes a MUST, and the update migration ledger records applied/skipped per change block.
- **v0.3.1** (2026-08-05)
  - Added: doctor link-level back-links, version metadata checks, the ID union scan and the status progress overview.
  - Fixed: the `update-version` cwd and the init self-check.
- **v0.3.0** (2026-08-04)
  - Added: `/agentspace-doctor` deep health check with a deterministic core, per-file review, cross-history audit and tiered `--fix`.
- **v0.2.12** (2026-08-04)
  - Added: notes ↔ iteration back-link discipline.
- **v0.2.11** (2026-08-04)
  - Changed: the update flow is hardened in the skill text.
- **v0.2.10** (2026-08-02)
  - Fixed: five findings from the external audit.
- **v0.2.9** (2026-08-02)
  - Changed: the daily skill is slimmed, and the Chinese skill is fixed.
- **v0.2.8** (2026-08-02)
  - Added: iteration readmes record host start/end commits automatically.
- **v0.2.7** (2026-08-02)
  - Added: the knowledge distillation workflow (SHOULD) and a notes tag column.
- **v0.2.6** (2026-08-02)
  - Added: doctor checks for resume-block freshness and placeholder drift.
- **v0.2.5** (2026-08-02)
  - Added: the wrap-up protocol, result-section gates and MUST rule levels.
- **v0.2.4** (2026-08-02)
  - Fixed: the v0.2.3 template regression with duplicated sections.
- **v0.2.3** (2026-08-02)
  - Changed: an iteration is redefined as a code/state change step, and the template moves to code change.
- **v0.2.2** (2026-08-02)
  - Changed: scripts are converted to English.
  - Fixed: CJK slug truncation.
- **v0.2.1** (2026-08-02)
  - Added: the data and examples modules.
- **v0.2.0** (2026-07-31)
  - Changed: skills become English-primary, and `/agentspace-update` migrates through changelogs.
- **v0.1.0** (2026-07-31)
  - Added: initial release with the plan + iteration dual mainline, entry views and scripts-only indexes.

Per-version change notes and migration guidance live in `skills/agentspace-update/versions/`.

## License

MIT
