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
- **A plan is a package, not a file.** Each plan lives under `plan/todo/NNNN-slug/` or `plan/done/NNNN-slug/` and contains required `plan.md`, `progress.md`, `content_index.md` and a fixed classified `content/` tree.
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
5. `complete-plan.sh` validates acceptance evidence, content registration, report requirements and contract integrity, then moves the package to `plan/done/`.

`plan.md` is never silently rewritten. The agent reports discovered problems under `progress.md` → `Proposed contract changes`. A change proceeds only when the user names the plan and section; `revise-plan.sh` replaces exactly that section and appends an audit entry.

## Commands and Skills

On ZCode, explicit workflows use thin commands: `/agentspace-init`, `/agentspace-init-light`, `/agentspace-update`, `/agentspace-doctor`, `/agentspace-status`, `/agentspace-mode`, `/agentspace-handoff-produce` and `/agentspace-handoff-consume`. Platforms without commands invoke the matching skill by name.

The daily `agentspace` skill is automatic for project work. `agentspace-better-exp` provides experiment-design interrogation for `exp-plan` packages; `agentspace-better-exp-report` guides tracked reports and figures. `agentspace-code-clean` supplies passive hygiene rules and explicit cleanup procedures. `agentspace-parallel` is deprecated and explicit-use only.

## Safety and Gates

- **Contract integrity** — `plan/index.md` pins `plan.md`; doctor reports any mismatch and never repairs it.
- **Template validation** — `plan-check.py` checks frontmatter, headings, tables, statuses, acceptance coverage, task/round traceability, content registration and completion evidence.
- **Scripts only for views** — `plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md` and register tables are maintained by scripts.
- **Commit gate** — `commit-check.sh` blocks bookkeeping ids, experiment-output signatures, large blobs and `AGENTSPACE/` content in registered code repositories. Code hygiene rules are built into the default workflow.
- **Update safety** — update preflight, rollback tags and deterministic asset replacement are atomic. Version 2.0 refuses upgrades from 1.x workspaces; create a new workspace instead.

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
├── agentspace-handoff/           # Session handoffs
├── agentspace-code-clean/        # Code/comment/commit hygiene
├── agentspace-parallel/          # Deprecated explicit-use parallel workspaces
├── agentspace-better-exp/        # Experiment-design interrogation
└── agentspace-better-exp-report/ # Experiment report guidance
tests/ self-test.sh verify-release.sh rehearse-update.sh new-version.sh   # Release tooling
benchmark/                                                               # Release-line benchmark
```

## Version Management

- Each release stores `CHANGELOG.md` and `architecture.json` under `skills/agentspace-update/versions/`.
- Updates run a read-only preflight, deterministic asset replacement and post-update verification with rollback tags.
- **v2.0.0 is a clean break.** The update flow explicitly refuses a 1.x → 2.x upgrade before writing anything; 2.0 workspaces start with the v2 schema.
- Conservative update mode confirms the plan before writing; `--force` only skips that confirmation.

## Release History

- **v2.0.0** (2026-12-22)
  - Added: unified schema-driven plan packages with `dev-plan` and `exp-plan`, required `plan.md` / `progress.md` / `content_index.md` and fixed content categories.
  - Added: contract hash pinning, section-scoped `revise-plan.sh`, template validation, content registration checks and completion evidence gates.
  - Changed: removed the standalone exp and base-plan modules; experiment goals are `exp-plan` packages.
  - Changed: 1.x workspaces cannot upgrade to 2.x; preflight refuses before any write.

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
