# AGENTSPACE

[Chinese documentation](README.zh-CN.md)

A cross-platform plugin providing git-managed agent workspaces for experiment/iteration-driven projects.

All functionality ships as agent skills. Every supported platform (ZCode / Codex / Kimi) loads them from `skills/`, and platforms with slash commands (ZCode) additionally get thin `/agentspace-*` command wrappers that delegate to the skills. Initialize explicitly (ZCode: `/agentspace-init`; elsewhere: ask the agent to run the `agentspace-init` skill) to create `AGENTSPACE/` (independent git repo) + root `AGENTS.md` guide in your project — or `/agentspace-init-light` (skill `agentspace-init-light`) for a plan-only light workspace. The agent then maintains workspace state automatically in sessions involving experiments, code changes, or project iteration, with milestone commits.

A **light workspace** contains only the plan module — `plan.md` + `plan/` with the full base-plan lifecycle — while shipping the complete `scripts/` + `templates/` set. Module-bound transition scripts (iterations, exp, register, handoff) refuse with an actionable hint, and `/agentspace-update` expands the workspace to the full shape (plans and user content preserved).

## Core Concepts

- **Plan → Iteration strict one-to-many**: a task becomes one or more plans (globally incrementing index, never reused). Each iteration is a code/state change step within a plan, belonging to exactly one plan
- **Base plans are immutable direction anchors**: a direction spanning many plans is anchored once in `plan/base/` (separate base:NNNN counter). Derived plans declare lineage via `--base NNNN`. After user review the file is checksum-frozen, and drift from the anchor becomes an explicit user decision
- **Entry files are views, filesystem is source of truth**: `plan.md` keeps Todo + latest 10 Done, `iterations.md` keeps in-progress + latest 10 completed. Full history lives in `plan/index.md`/`iterations/index.md`. All indexes are written exclusively by `AGENTSPACE/scripts/`
- **Content documents authored by agent**: plan docs, iteration readmes, notes use `templates/` scaffolds
- **Experiment data saved locally, excluded from git**: `iteration_NNNN/data/` is gitignored regardless of size
- **Commit discipline for key code repos**: key repos are registered in `.agentspace-repos` (user-confirmed). Every commit must first pass the `commit-check.sh` gate — bookkeeping ids and experiment artifacts never leak into code repos (see "Key Code Repos & Commit Discipline" below)

## Workspace Structure

```
<project>/
├── AGENTS.md                  # Root guide: project overview + env + key repos + when-to-read rules
├── worktrees/  .locks/        # deprecated agentspace-parallel lanes & coordination locks (created on demand; gitignored)
└── AGENTSPACE/                # Independent git repo
    ├── AGENTS.md              # Core entry (English): layout / modules / reading rules / discipline
    ├── plan.md                # Entry: Todo + Done (latest 10) + Base anchors
    ├── plan/{index.md, todo/, done/, base/}   # base/ = immutable direction anchors
    ├── iterations.md          # Entry: in-progress + latest completed (10)
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}
    ├── exp.md                 # Entry: Todo + Doing + latest completed (10) — one exp = one goal (opt-in enrollment; follow-up rounds fold in, closed goals reopen)
    ├── exp/{index.md, todo/, doing/, done/}   # Manual lifecycle; index links plans/iterations/commits/configs
    ├── exp/exp_data/exp_NNNN/ # Complete local-only experiment record (full logs; gitignored; linked-iteration data copied here)
    ├── env.md                 # Experiment environment (container / conda / GPU / dependencies) — the single source of truth
    ├── data.md + data/        # On demand: shared inputs (training sets / model weights / symlinks; gitignored)
    ├── utils.md + utils/      # On demand: reusable tools (plotting / machine status / log analysis...)
    ├── notes.md + notes/      # Persistent knowledge (with source evidence)
    ├── register.md            # On-demand module registry (project-specific extensions)
    ├── handoff/               # One-shot session handoffs (index.md committed; handoff_*.md disposable, gitignored)
    ├── .agentspace-version.json       # Workspace version tracking
    ├── .agentspace-architecture.json  # Current architecture snapshot
    ├── .agentspace-repos              # Key code-repo registry (written only by scripts/repos.sh)
    ├── .agentspace-whitelist          # External-dependency whitelist (standalone mode)
    ├── .agentspace-parallel-workspace.txt  # Deprecated parallel-workspace coordination table (doing/test/merge + sticky notes; created on demand, gitignored)
    ├── templates/  scripts/  .gitignore
```

## Installation

Install this repository through the plugin mechanism supported by your platform and enable it — the repository ships native manifests for the supported platforms (ZCode / Codex / Kimi). Installation is always performed by the user.

## Usage

### Skills (all platforms)

Skills are the functional delivery unit — they behave identically on every supported platform. Skills marked *Explicit only* trigger only when the user asks for them by name (or via the ZCode command below).

The class model and description budgets live in [skills/SKILL-TAXONOMY.md](skills/SKILL-TAXONOMY.md): active skills are explicit-only and carry a short routing label, passive skills are auto-triggered from a description with enough trigger context, and the deprecated parallel skill is an explicit-only active skill.

| Skill | Trigger | What it does |
| --- | --- | --- |
| `agentspace` | Automatic (guarded) | Daily workspace management in sessions involving experiments, code changes, or iteration; stays out of project-unrelated chat |
| `agentspace-init` | Explicit only | Initialize the workspace — the only entry, idempotent |
| `agentspace-init-light` | Explicit only | Initialize a light workspace — plan module only (plans + base plans; iterations/exp/... not initialized; expand later via /agentspace-update) |
| `agentspace-update` | Explicit only | Migrate the workspace to the current plugin version; conservative by default, `--force` for aggressive |
| `agentspace-doctor` | Explicit only | Deep health check — deterministic consistency, `--minor` per-file review, `--major` cross-history audit, `--fix` tiered repairs |
| `agentspace-status` | Explicit only | Status workbench — project overview, current state, soft alerts |
| `agentspace-mode` | Explicit only | Switch workspace mode (hybrid default / standalone); manage the dependency whitelist |
| `agentspace-handoff` | Explicit only | One-shot session handoffs — produce a context snapshot at session close, consume it (read, then delete) at the next start |
| `agentspace-base-plan` | Situational — user asks for a base plan or a direction anchor | Base plans — immutable direction anchors in `plan/base/` (separate counter, `--base NNNN` lineage on derived plans); holds the review gate: draft written, session ends, user comments on the file; activation pins a checksum and freezes the file (doctor-audited) |
| `agentspace-exp` | Explicit — `/agentspace-exp`; situational — one-time offer on an experiment mention | Experiment records — one exp = one goal holding a group of rounds: holds the enrollment gate (opt-in only, new GOALS only; correctness-verification runs never enrolled) and drives the manual lifecycle; follow-up rounds under the same goal fold into the open exp (closed goals reopen via reopen-exp.sh), never a new exp per round; delegates design alignment to agentspace-better-exp and reports to agentspace-better-exp-report |
| `agentspace-code-clean` | Passive default — before every commit in a registered key repo; active level explicit-only | Two-level hygiene — SKILL.md carries the default rule layer (commit gate, comment MUSTs, commit-text rules; merged union of x-code-clean and x-better-commit), CLEANUP.md the explicit-only post-processing procedures (clean past code/comments over any range, rewrite commit messages, rebuild history safely) |
| `agentspace-parallel` | **Deprecated (v1.7.0)** — only on explicit user request, or when native worktrees are unsuitable (proposed once with the reason, user-confirmed); the default for parallel plans is the host's native worktree feature | Local PR-like parallel workspaces — one worktree lane per plan, in-lane implementation and verification, one CAS squash-merge commit back to mainline after user confirmation; kept, fix-only |
| `agentspace-better-exp` | Situational — after the user opts into recording an experiment | Experiment-design interrogation before launch — five axes (scope, baseline/control fairness, measurement accuracy, data completeness, reproducibility/stopping), one question at a time with a recommended answer |
| `agentspace-better-exp-report` | Situational — writing a report/summary/figures from recorded experiment data | Figure and prose standards for experiment reports — reuse project plotting tools, colorblind-safe palette, error bars with stated n; self-containment is the core prose rule |

### Commands (ZCode convenience)

On ZCode, each explicit skill also has a slash command that delegates to it via the command's `skills:` frontmatter. On platforms without slash commands, ask the agent directly — e.g. "run the agentspace-doctor skill with --minor".

```text
/agentspace-init                                # initialize          (skill agentspace-init)
/agentspace-init-light                          # initialize light — plan module only (skill agentspace-init-light)
/agentspace-update [--force]                    # migrate workspace   (skill agentspace-update)
/agentspace-doctor [--minor | --major] [--fix]  # deep health check   (skill agentspace-doctor)
/agentspace-status                              # status workbench    (skill agentspace-status)
/agentspace-mode                                # mode control        (skill agentspace-mode)
/agentspace-exp [title]                         # record an experiment — enrollment gate + lifecycle (skill agentspace-exp)
/agentspace-handoff-produce [--name <name>] [--description <text>]  # session close (skill agentspace-handoff)
/agentspace-handoff-consume [--name <name>] [--keep]                # session start (skill agentspace-handoff)
```

After initialization, the agent manages the workspace in relevant sessions:

```bash
AGENTSPACE/scripts/new-plan.sh "baseline reproduction"
AGENTSPACE/scripts/new-iteration.sh 1 "run training pipeline"
AGENTSPACE/scripts/close-iteration.sh 1 "acc=0.91, target met"
AGENTSPACE/scripts/complete-plan.sh 1 done "reproduction successful"
AGENTSPACE/scripts/new-exp.sh "latency benchmark" --plan 1 --iteration 1     # opt-in experiment records (configs → exp/exp_spec/); one exp = one goal — follow-up rounds append into it
AGENTSPACE/scripts/complete-exp.sh 1 done "baseline 42ms vs optimized 31ms" --commit "myrepo@a1b2c3d"
AGENTSPACE/scripts/reopen-exp.sh 1 "late follow-up"                       # a closed goal takes follow-up rounds by reopening, never a new exp
AGENTSPACE/scripts/status.sh <plugin-version>   # Status summary (the version is optional; pass it to see drift)
AGENTSPACE/scripts/doctor.sh          # Consistency check / repair
```

Plan titles must yield a compliant filename slug — lowercase english words, digits and single hyphens only (spaces become hyphens. Titles with CJK, uppercase or punctuation are refused before anything is written, never consuming an id). Iteration titles are free-form.

One-shot session handoffs work in any session, with or without in-progress plans. `/agentspace-handoff-produce` names the snapshot semantically — conflicts are refused, never auto-renamed. Doctor audits the module for residue consistency and reports staleness (unconsumed > 7 days), never auto-deleting. `AGENTSPACE/scripts/status.sh` lists pending handoffs.

## Key Code Repos & Commit Discipline

Experiment projects typically have one or more key code repos alongside the workspace. AGENTSPACE keeps the code repos clean while all bookkeeping stays in the workspace:

- **Registry**: key repos are registered in `AGENTSPACE/.agentspace-repos` (one path per line). Registration and removal always require explicit user confirmation, written only by `scripts/repos.sh`
- **Commit gate (MUST)**: before any `git commit` in a registered repo, the agent runs `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and commits only on PASS. Blocked: bookkeeping ids (`plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN` and variant spellings) in the message **and in ADDED code/comment lines**, experiment-output signatures (`events.out.tfevents.*`, top-level `wandb/` `mlruns/` `lightning_logs/`), blobs ≥ 50MB, and any `AGENTSPACE/` content leaking into the code repo. Blocked experiment output is moved into the iteration's `data/` instead of deleted
- **Commit-text quality**: the title is a one-line description of the actual change — no experiment/run identifiers, no bookkeeping narrative. Attribution lives in the iteration readme (host start/end commit SHAs), never in the code repo
- **Code hygiene (built-in)**: code, comments, and commit text in registered repos follow the agentspace-code-clean rules by default. The comment MUSTs ban feedback-driven or context-missing residue, redundancy, test-instance citations, process narration, and machine fingerprints or secrets. The commit title and body follow the commit-text rules. Cleaning up past code or history runs only on the user's explicit request, per the skill's CLEANUP procedures
- **Ex-post audit**: `scripts/doctor.sh` (key-repo registry consistency, recent-commit discipline audit) plus `/agentspace-doctor` report violations — report-only. History is never rewritten automatically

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
skills/                           # The functional unit — portable across platforms
├── agentspace/                   # Daily management (automatic, guarded)
├── agentspace-init/              # Initialization (explicit only) + init script + all template assets
├── agentspace-init-light/        # Light initialization (explicit only) — plan module only + init script + light assets
├── agentspace-update/            # Update/migration (explicit only) + version archives + DEVELOPMENT.md
├── agentspace-doctor/            # Deep audit (explicit only)
├── agentspace-status/            # Status workbench (explicit only)
├── agentspace-mode/              # Mode control (explicit only)
├── agentspace-handoff/           # Session handoffs (explicit only)
├── agentspace-exp/               # Experiment records — enrollment gate + lifecycle (trigger; command /agentspace-exp)
├── agentspace-code-clean/        # Two-level hygiene for registered key repos — passive rules in SKILL.md + explicit-only CLEANUP procedures
├── agentspace-parallel/          # Local PR-like parallel workspaces (deprecated since v1.7.0)
├── agentspace-better-exp/        # Experiment-design interrogation (situational)
└── agentspace-better-exp-report/ # Experiment report/figure writing guidance (situational)
tests/  self-test.sh  verify-release.sh  rehearse-update.sh  new-version.sh  push-retry.sh   # Release tooling (repo-side, not part of the plugin)
```

## Version Management

Each plugin version maintains a version archive (`CHANGELOG.md` + `architecture.json`) under `skills/agentspace-update/versions/`. The `/agentspace-update` command uses these archives to migrate workspaces. A read-only preflight script gates the run: nothing is written unless the ledger is clean, is its own git repo and is not newer than the plugin. Deterministic scripts then replace the plugin-managed files, sync AGENTS.md and verify the result. An update is atomic — a failure at any step rolls the workspace back. Conservative mode (default) confirms the plan before anything is touched. `--force` only skips that confirmation.

See `skills/agentspace-update/DEVELOPMENT.md` for the contributor guide on adding new versions.

## Release History

| Version | Date | What changed |
| --- | --- | --- |
| v1.9.3 | 2026-12-03 | Documentation prose pass — the core docs drop history/process residue and split compressed semicolon sentences; the active skill bodies get the same review; the deprecated parallel skill no longer tells every session to run doctor at wrap-up; the workspace AGENTS.md editions and two templates follow (step 8a + sync); the code-clean example IP becomes a documentation-range address. No schema or behavior change |
| v1.9.2 | 2026-12-03 | Doctor rules refined — `status.sh` and `mode --standalone` run doctor again as part of their own checks; the workspace AGENTS.md editions no longer list doctor as a fixed step (wrap-up is two steps; deeper audits are explicit); the doctor skill is explicit-only while noting the script may be called by status/mode; `t59` pins the split |
| v1.9.1 | 2026-12-03 | Doctor is explicit-only — the wrap-up rule, `status.sh`, `mode --standalone` and both init scripts no longer run it; the workspace AGENTS.md editions, the doctor skill and script error messages say so; the only remaining script-level calls are inside the explicit `/agentspace-update` transaction; `t59` proves status and mode never reach the script |
| v1.9.0 | 2026-12-02 | Humanize root agent document — the project-root `AGENTS.md` installed by `/agentspace-init` and `/agentspace-init-light` ends with the `## 中文场景沟通` section and its `### 禁词表` (the user's text verbatim, heading levels adapted); both editions share the section, the root-template budget rises to 6144 bytes, and `t58` pins the section position and both init paths. Existing workspaces are not rewritten (the file sits outside the ledger) |
| v1.8.3 | 2026-12-02 | Audit-feedback fix pack — doctor prints a snapshot header (HEAD / dirty-set hash / timestamp) and groups dirty files by owner; the external-reference scan prunes `exp/exp_data/`, `data/` and `iterations/*/data/`, with `--data-links` aggregating absolute data symlinks by area; `complete-plan` refuses while a linked iteration is in progress; `mode --list` ignores blank lines; base-plan and register-module transitions carry commit hints; the changelog maps the audit's adopted / already-covered / declined items |
| v1.8.2 | 2026-12-02 | Skill taxonomy and description diet — all 14 skills are classified **active** (explicit-only, ≤256 characters, using the xskills fixed opening `Explicit-only: invoked ONLY when …; never auto-triggered.` plus one identity line) or **passive** (auto-triggered by the agent from a ≤1024-character description) in `skills/SKILL-TAXONOMY.md`; passive descriptions carry the activation context, the deprecated `agentspace-parallel` is active with the minimal label `Explicit-only: deprecated — absolutely forbidden to use.`, `verify-release [17]` plus `t56` enforce the openings and budgets, and dogfooding surfaced a `revise-iteration.sh` / doctor column off-by-one that this release fixes. Plugin-side; step 8a updates two workspace scripts, no user content changes |
| v1.8.1 | 2026-12-02 | Lifecycle-lab fix pack — the documented 1.6.1 → 1.8.1 chain now works with kept modules (`retire-module`/`register-module` resolve the legacy registry heading); index links are file-relative with `normalize-index` / `fix-plan-index` migrations; `update-verify` gains `--current` for post-update audits; the correction rule gains a legal `revise-iteration` path and three explicit tiers; doctor reports content links, data artifacts, plan lifecycle and note Status/Current/index consistency as hints; notes gain Status/Supersedes/Current plus `notes-migrate` / `refresh-note-index`; plan/run-log schema targets match the templates; the light edition guard cannot be bypassed by a hand-created directory; status, exp-report language and doc drift are fixed |
| v1.8.0 | 2026-12-01 | Historical knowledge correction — a record contradicted by verified facts (code, commits, `env.md`, current indexes) is corrected or deleted on discovery, with a `corrected:` line naming the evidence, and milestone-committed; no closing gate. Active `plan/base/` files stay untouched (reported), plan-document statements and user rules need the user's confirmation; doctor reports an evidence-less correction line as a hint only |
| v1.7.4 | 2026-12-01 | English-only surface — every shipped artifact except the `.zh-CN` editions speaks English: workspace scripts (comments, output, errors, commit hints), templates, entry views and index tables, English skills and commands, README and DEVELOPMENT; user-written workspace content is never translated. The structural schema is English too (section headings, table columns, status words, placeholder comments) and an existing workspace migrates it with one idempotent `rename-schema` verb under a permanent old → new mapping table; `plan/base/` stays immutable, reference integrity is verified after migration; `.gitignore` moves to an English user-region marker while `replace` still recognises the old one and preserves the user region |
| v1.7.3 | 2026-11-25 | Taxonomy rework — examples and tests leave the built-in set (reusable configs and test scripts live with the code), `env.md` becomes the single source of truth for the experiment environment, `data` and `utils` become on-demand modules (`optional-module.sh enable|disable`), enrolled experiments' configs move to `exp/exp_spec/`; the migration is fully traceable (reference census, old → new mapping table, new `seed` / `retire-module` verbs, zero new broken links and zero retired-path references verified, base plans never rewritten) and a module that holds content is kept and registered instead of deleted; the module section becomes a placement decision table, the iteration readme template gains a run-record table with `data/runs/r<N>/`, doctor gains report-only organization hints |
| v1.7.2 | 2026-11-25 | Workspace AGENTS.md family rewritten in English and simplified (full 18332 → 12070 bytes, light 10251 → 8382; rules kept) and migrated through the first real `sync-agents-md` (managed-heading aliases carry added lines into renamed sections; the plugin's guidance and placeholders inside user-owned sections follow the asset, the workspace's own lines stay; one line covers both editions through repeatable `--baseline`; every archive from v1.7.1 on ships its two AGENTS.md assets); light-workspace expansion completed (a light workspace at the current version can expand, an expansion sync covers chains without a sync line, `expand-light` creates the iterations index and keeps ignored directories out of the manifest, the verifier refuses a light block that survived); resident context slimmed (daily skill 118 → 69 lines, descriptions 7714 → 5252 chars, new context-budget gate); milestone commits stage explicit paths; eight inline row rewrites collapsed into `as_set_row_cells` (byte-identical output); gate: all-skill rule-token and command parity, append block = template section, snapshot pair; rehearsal runs the old version's own init on a marked-up workspace plus a light → full path; new t45 / t46 |
| v1.7.1 | 2026-11-25 | Update-flow safety hardening — four plugin-side scripts now carry the deterministic steps (`update-preflight.sh` read-only gate, `update-assets.sh` for managed files / relocations / rollback / AGENTS.md sync, `update-verify.sh`, an explicit-root `update-version.sh`); updates are atomic: refusal happens at plan confirmation and any failure rolls the workspace back; a downgrade, a dirty ledger, a ledger without its own git repo, a symlinked managed path or an archive-chain gap blocks before anything is written; `.gitignore` splits into a plugin-managed region and a workspace region whose rules survive updates; AGENTS.md migrations become a baseline sync (first used by a later release); update skill EN/zh fully aligned; new t42/t43/t44 regressions |
| v1.7.0 | 2026-11-25 | agentspace-parallel deprecated (kept, fix-only) — parallel plans default to the host agent's native worktree feature; the skill is used only on explicit user request, or when native worktrees are unsuitable (agent proposes once with the reason, user confirms); the workspace AGENTS.md `并行工作区约定` rule gains the native-worktree defaults (worktree sessions reach the ledger scripts and the commit gate through the project-root path that carries AGENTSPACE/; merge-back = one squash commit per repo per plan after absorbing the mainline and re-testing); skill description and body carry the deprecation gate in both languages, plan/iteration templates no longer point at the skill; scripts unchanged, lane machinery (parallel-workspace.sh, doctor [15] lane audits, status lane folding) kept; new t41 regression |
| v1.6.1 | 2026-09-24 | exp goal grouping — one exp = one goal holding a group of experiment rounds: new GOALS only go through the enrollment gate, follow-up rounds (new parameter rounds, re-measurements, incremental results) fold into the open exp via the manual's new `轮次` section (run-prefixed configs, per-run data dirs) with no re-confirmation; closed goals reopen via the new reopen-exp.sh (done→doing, previous conclusion preserved in the manual's `日志`, completion snapshot cleared); complete-exp tightens to goal-conclusion timing; as_remove_row_section fixed to match section headings literally (parenthesised names silently never matched); bilingual skills/AGENTS.md assets/README synced, t40 regression, t13/t39/gate extensions |
| v1.6.0 | 2026-09-13 | New skill agentspace-init-light + /agentspace-init-light — plan-only light workspace (plan.md + plan/ with the base-plan lifecycle; the full scripts/templates set shared with init); module-bound scripts refuse with an expansion hint via the new lib.sh as_require_module guard; complete-plan adapts its closing hint when the notes module is absent; the update flow gains the light→full expansion contract (expand from the canonical assets before the changelog chain); release gate gains the init-light asset contract check [15] |
| v1.5.3 | 2026-09-12 | code-clean rule hardening from file review — comments must be self-contained in the current code (feedback-driven and context-missing comments banned; the pre-change code counts as missing context); the four-way tier bullet split into individual MUSTs; process narration upgraded from WARN to MUST; a new MUST bans machine fingerprints (IPs, hostnames, user paths) and secrets; the comment rules now bind commit text explicitly; the SKILL descriptions slimmed to a must-read-this-file directive |
| v1.5.2 | 2026-09-11 | Parallel primitives from the field test — `new-plan.sh --claim NNNN` atomically reserves a specific id for concurrent lanes; the commit gate recognizes a lane worktree of a registered repo through its main checkout (no per-worktree registration); `parallel-workspace.sh --worktree` builds the canonical lane layout (idempotent, reuses a kept branch); `--recv` no longer echoes own broadcasts; doctor [0] names active lanes when the ledger is dirty |
| v1.5.1 | 2026-09-11 | Gate-criteria fixes from the 100-round field test — results gates read section content instead of template-comment presence; transition scripts pin the milestone commit with the exact path list; the commit gate refuses empty staging and gains `--commit` (committed message byte-identical to the gated one); handoff consume dumps the snapshot before destroying it |
| v1.5.0 | 2026-09-10 | Base plans — immutable direction anchors under `plan/base/` (separate base:NNNN counter, Base section in plan indexes, `--base NNNN` lineage); three lifecycle scripts with a checksum-pinned activation freeze, doctor [17] immutability audit, commit-gate ban on base ids, and the 13th skill agentspace-base-plan carrying the user-review flow (draft written → session ends → user comments on the file) |
| v1.4.0 | 2026-09-09 | agentspace-code-clean restructured into two levels — passive rule layer in SKILL.md (default load; merged rule union of x-code-clean comment tiers and x-better-commit commit-text rules) plus an explicit-only active level (CLEANUP.md post-processing: scope rules, classification, report-then-confirm, commit rewrite, history-rebuild safety); code hygiene becomes a built-in AGENTS.md rule; changelog and README follow the merged commit-text focus rules |
| v1.3.1 | 2026-09-09 | New `/agentspace-exp` command + trigger skill (experiment-record enrollment gate and lifecycle; design/report delegate to the two better-exp skills); better-exp-report prose rule reframed from an English-term whitelist to a community-default test; READMEs rewritten to one-line skill and release summaries; release-gate description cap tightened to 1000 chars |
| v1.3.0 | 2026-09-08 | Experiment records (exp module) — opt-in enrollment, manual todo/doing/done lifecycle with three scripts, mandatory configs in `examples/exp_spec/`, local-only full records in `exp_data/`, commit-gate ban on exp ids, doctor [16] consistency, plus two new skills (agentspace-better-exp, agentspace-better-exp-report) |
| v1.2.5 | 2026-09-08 | agentspace-code-clean EN description trimmed 1094→890 chars to fit the host's 1024-character cap; trigger-critical content intact |
| v1.2.4 | 2026-09-08 | Frontmatter YAML hotfix — three descriptions contained a colon-space sequence that broke PyYAML hosts; release gate gains a real-YAML parse check |
| v1.2.3 | 2026-09-08 | parallel-workspace.sh fixes — GNU date fallback (stale-merge takeover works on Linux), trailing-backslash refusal (exit 3), idempotent `--merge` re-stamps MERGELOCK (stale window runs from last activity) |
| v1.2.2 | 2026-09-08 | as_lock hardening — bounded acquire wait, placeholder pid written immediately after mkdir, pid-reuse mtime grace (constants env-tunable) |
| v1.2.1 | 2026-09-07 | new-plan slug hard-check — non-compliant titles refused before any write and never consume an id |
| v1.2.0 | 2026-09-07 | Collaborative agent workspace — parallel-workspace.sh shared plan-state table + async sticky notes, one file lock, exclusive merge slot with 15-min stale takeover |
| v1.1.0 | 2026-09-07 | AGENTS.md user-rules section + two discipline MUSTs; commit-gate report-only wide-net candidates; doctor `--major` Blocks 6/7 (notes quality, cross-plan conflicts); code-clean batch comment review |
| v1.0.1 | 2026-09-05 | agentspace-parallel behavior fix — change-surface intersections never block admission; the single blocking point is merge-back (§7h) |
| v1.0.0 | 2026-09-05 | New skill agentspace-parallel — local PR-like parallel workspaces (per-plan lanes, CAS squash merge-back); lock-before-id race fix in plan/iteration creators |
| v0.6.4 | 2026-09-01 | Commit gate extends the bookkeeping-id ban to ADDED diff lines; skill renamed agentspace-code-clean; release-tooling self-hosting guards |
| v0.6.3 | 2026-08-19 | Added the Kimi-compatible manifest (`kimi.plugin.json`) with triple-manifest version sync and release validation; shared skill descriptions, instructions, workspace assets, and command behavior unchanged |
| v0.6.2 | 2026-08-16 | Added the Codex-required plugin manifest and release validation while leaving shared skill descriptions, instructions, workspace assets, and command behavior unchanged |
| v0.6.1 | 2026-08-15 | Commit-text quality: gate + doctor blank-title rule (lib.sh single source) + agentspace-commit quality rubric (title = one-line description of the change; no experiment/run identifiers; title/body must match the diff) + doctor three-dimension commit audit |
| v0.6.0 | 2026-08-15 | Commit discipline: key code-repo registry (.agentspace-repos + repos.sh, user-confirmed registration) + agentspace-commit skill + commit-check.sh gate + doctor registry-consistency and ex-post-commit audits + status key-repo section + init registration step + standalone whitelist exemption |
| v0.5.3 | 2026-08-11 | status recent-activity 4-part restructure (mainline soft slot / host code commits / workspace events / ledger) + session-entry last-closed anchor + `/agentspace-status` version gate + third-party verification fixes |
| v0.5.2 | 2026-08-07 | `/agentspace-mode` command: workspace mode control (hybrid default / standalone) + external-dependency whitelist (.agentspace-whitelist, large ≥1G auto-exempt, small needs explicit user confirmation) + doctor standalone external-ref check (minor face, --fix large-only) + AGENTS.md mode block |
| v0.5.1 | 2026-08-06 | risk-audit fixes: complete-plan ENVIRON+shield, doctor guards/id-normalization/latest FIX-gate, handoff consume dual-match, update-version atomic write, python 3.6 compat, atomic index appends + regression tests + script pattern discipline + status recent-activity event stream + commit summaries |
| v0.5.0 | 2026-08-06 | status workbench: `/agentspace-status` command + skill (hard-script aggregation, strict template, subagent project paragraph) + status.sh rewrite (overview/versions/progress escape-aware/recent-10/soft-alert shape checks/handoffs) + `\|` escape-aware fixes (close-iteration index rewrite, as_row_cell) + zh-CN doc sync (example numbers, two-phase verify gate) + architecture subsections + regression tests |
| v0.4.1 | 2026-08-05 | handoff doctor audits (consistency, staleness) + status summary + cleanup batch (--list \| fix, close-iteration diff, doctor register-consistency check, --keep marker) + risk-audit fixes + bash ecosystem hardening (env gate, LC_ALL=C) + upgrade-chain GAP fixes + replay regression test |
| v0.4.0 | 2026-08-05 | handoff module (one-shot session handoffs: produce/consume) + command naming unified to `/agentspace-*` (breaking) |
| v0.3.3 | 2026-08-05 | 24h-review hardening: atomic writes completed, legacy-safe update-version anchor, `--fix` heading-drift tolerance + visible failures |
| v0.3.2 | 2026-08-05 | lesson distillation is now a MUST; update migration ledger (applied/skipped per change block) |
| v0.3.1 | 2026-08-05 | doctor link-level back-links + version metadata checks; ID union scan; update-version cwd fix; status progress overview; init self-check |
| v0.3.0 | 2026-08-04 | `/agentspace-doctor` deep health check (deterministic core + per-file review + cross-cutting audit, tiered `--fix`) |
| v0.2.12 | 2026-08-04 | notes↔iteration back-link discipline |
| v0.2.11 | 2026-08-04 | update-flow hardening (skill text) |
| v0.2.10 | 2026-08-02 | audit-fix release (5 external-audit findings) |
| v0.2.9 | 2026-08-02 | daily skill slimmed; CN skill fixed |
| v0.2.8 | 2026-08-02 | host start/end commits auto-recorded in iteration readmes |
| v0.2.7 | 2026-08-02 | knowledge distillation workflow (SHOULD); notes tag column |
| v0.2.6 | 2026-08-02 | doctor resume-block freshness + placeholder-drift checks |
| v0.2.5 | 2026-08-02 | wrap-up protocol + result-section gates + MUST rule levels |
| v0.2.4 | 2026-08-02 | v0.2.3 template regression fixed (duplicated sections) |
| v0.2.3 | 2026-08-02 | iteration redefined as a code/state change step; template → code change |
| v0.2.2 | 2026-08-02 | scripts converted to English; CJK slug truncation fixed |
| v0.2.1 | 2026-08-02 | data + examples modules |
| v0.2.0 | 2026-07-31 | skills English-primary; `/agentspace-update` changelog-driven migration |
| v0.1.0 | 2026-07-31 | initial release: plan + iteration dual mainline, entry views, scripts-only indexes |

Per-version change notes and migration guidance live in `skills/agentspace-update/versions/`.

## License

MIT
