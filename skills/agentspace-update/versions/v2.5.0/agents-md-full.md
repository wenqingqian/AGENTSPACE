# AGENTSPACE Workspace

> Entry point for `AGENTSPACE/` (the ledger, its own git repo): module rules and discipline. Read before any plan, experiment, code change or iteration work; keep in context with `env.md` and `iterations.md`.

## agentspace mode
hybrid

## Project Overview

AGENTSPACE 是一个跨平台插件, 面向实验/迭代型项目提供基于文件的 git 管理 agent 工作区。
本工作区用于管理该插件的开发、维护和版本迭代。

**关键区别**:
- **插件产品** (skills/, commands/, 各平台插件清单): 插件本身的实现代码, 部署到用户工作区
- **插件开发项目** (AGENTSPACE/): 本工作区, 用于管理插件的开发计划、迭代、知识积累
- 插件本身也是一个可以用 AGENTSPACE 管理的工作区; 插件产品和插件开发项目是两个不同概念

## Host Repositories

- 插件源码仓库(宿主 git 仓库)关键路径:
  - `skills/` — 各 skill 目录; 工作区资产在 `skills/agentspace-init/assets/agentspace/`
  - `commands/` — `/agentspace-*` 斜杠命令入口; `.zcode-plugin/`、`.codex-plugin/`、`kimi.plugin.json` — 三平台插件清单; `marketplace.json`、`icons/` — 市场清单与图标
  - `README.md` / `README.zh-CN.md` — 用户文档; `skills/agentspace-update/DEVELOPMENT.md` — 贡献者指南
- 关系: `AGENTSPACE/` 是独立 git 台账仓库; 插件代码在宿主仓库, 台账只管理开发状态与索引。

## Registered Code Repositories

- **Registry**: `.agentspace-repos`, written only by `scripts/repos.sh` (`--add` / `--remove` / `--list`), paths relative to project root or absolute outside it. Registering or removing needs user confirmation; the ledger itself is never registered.
- **[MUST] Commit gate**: before `git commit` in a registered repo run `scripts/commit-check.sh <repo> "<message>"` and commit only on exit 0; an unregistered repo is registered first with user confirmation.
- **Messages and files**: no `plan:NNNN` / `iteration_NNNN` ids and no ledger narration in code commits; gate blocks experiment artifacts and large blobs (unstage, keep local, offer `.gitignore` line — user decides). Standalone mode: registered repos are exempt from whitelist semantics; deep audits run only on explicit request.

## Layout

`plan/index.md` is the source of truth for plan Status and Parent topology, and root `plan.md` is its script-built tree view beside `plan/`; each plan is a package `plan/NNNN-slug/` (permanent path, never moved). Other modules pair `<module>.md` with `<module>/` (`iterations`, `notes`), plus `env.md`, `register.md`, `handoff/index.md`, plugin-managed `scripts/`, `templates/` and `rule/` (never hand-edited) and `.agentspace-*` files. Optional `data.md`+`data/` and `utils.md`+`utils/` appear when enabled.

## Modules

Where content goes (on-demand procedure files are listed in the Reading Rules index below; follow their triggers):

| Content | Home |
| --- | --- |
| Research, development or experiment plan | `plan/index.md` row (`Status`/`Parent` source of truth) + root `plan.md` tree view + permanent `plan/NNNN-slug/` package |
| Code-change step | `iterations.md` row + `iterations/iteration_NNNN/readme.md` (code anchor) |
| Plan run records / artifacts | git-tracked `<package>/runs.jsonl` run records + local-only `<package>/content/runs/r<N>/` raw artifacts |
| Plan config / examples / research / reports | package `content/` categories, registered in `content_index.md` |
| How the project runs | `env.md` |
| Transferable lesson | `notes/` + row in `notes.md` (Source required) |
| Shared inputs / ledger tools | `data/` + `data.md` or `utils/` + `utils.md` (on-demand modules) |
| Custom module or session snapshot | `<name>.md` + `<name>/` + `register.md` row; or `handoff/` + `handoff/index.md` |

### plan packages — dev-plan and exp-plan

- Packages live permanently at `plan/NNNN-slug/` (permanent path; no status subdirectories). Package = `plan.md`, `progress.md`, `content_index.md`, `content/{config,examples,research,reports,runs}/` plus allow-listed docs (`design.md`, `research.md`, `report.md` for exp/research, `revisions.md`). `dev-plan` = development work; `exp-plan` = one experiment goal; `research-plan` = top-level research goal with a budget envelope nesting child dev/exp plans (requires `report.md` for exp/research close).
- `plan/index.md` (`Status`, `Parent` columns) is the source of truth for plan status and nesting; root `plan.md` (`## Active` tree) and `research-plan` `## Child plans` are script-generated read-only views (`as.py render-plan-view`). `progress.md` `status` and `index.md` `Status` must agree (script-written).
- `start-plan.sh` pins `plan.md` SHA-256 (`plan.md` is then user-owned). Child plans (`Parent != -` in `index.md`) are handled ONLY by their owning `research-plan` loop via controller verbs; plain lifecycle scripts refuse external calls on children.
- Run records append to git-tracked `<package>/runs.jsonl` (`run-trial` / `record-run` / `check-decision` — see [plan-packages.md](rule/plan-packages.md) and [research.md](rule/research.md)); `content/runs/` raw artifacts are local-only and gitignored. `Rounds` is rendered from `runs.jsonl` (never hand-edit).

### iterations — code-change steps

- One iteration = one code change inside an active plan (`new-iteration.sh <plan-id>` after confirmation; one plan may span several). `close-iteration.sh` freezes the readme and appends its result to parent `progress.md` Log.
- Keep daily state and next steps in `progress.md` only. Iteration readme holds Goal, Code changes, Environment (auto host start/end SHAs), Result and Log; replay diffs via `git -C <host> diff <start>..<end>` and never store patches or runs in gitignored `iteration_NNNN/data/`.

### env, data and utils — environment and on-demand modules

- `env.md` is the environment source of truth (update the day environment changes). Enable or disable `data` / `utils` only with user confirmation via `scripts/optional-module.sh` (`disable` requires an empty module).
- Shared inputs that outlive one run are registered in `data.md`; ordinary run outputs stay in the producing plan's `content/runs/`.

### notes, register and handoff

- `notes/`: transferable conclusions from `templates/note.md` with a real `Source` (`plan:NNNN` or `iteration_NNNN`) and Details link for iteration sources. `notes.md` (script-rebuilt projection) and `recall` admit verified `active` notes only; `recall` re-checks `Last verified`, `Scope` git drift and `Topic` conflicts live on every call. Search lessons with `python3 scripts/as.py recall "<query>"` before any grep of `notes/`, and run `scripts/refresh-note-index.sh` to sync `notes.md` after code changes. Treat `unverified` (including migrated legacy notes without `Last verified`), `contested` and `stale` notes as leads to re-check against current code, never as facts; promote with `verify-note` only after checking. Never apply `superseded` or `retracted` notes (audit history only). Lifecycle runs via `scripts/as.py` `new-note` / `verify-note` / `supersede-note` / `retract-note` (see [modules-and-notes.md](rule/modules-and-notes.md)). `register.md`: custom modules via `scripts/register-module.sh` after user confirmation.
- `handoff/`: one-time session snapshots produced and consumed only through `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or the `agentspace-handoff` skill).

## Reading Rules

1. **Always in context**: this file, `env.md`, `iterations.md` (re-read after compaction or when unsure). Rule detail files live in `AGENTSPACE/rule/` (plugin-managed, updated by step 8a).
2. Read `plan.md` for the tree view (`plan/index.md` for status/Parent queries); open a package's `plan.md`, `progress.md`, `content_index.md` and needed optional docs only — never preload all packages or `content/`.
3. Resuming work: pending handoff first if present; otherwise active plan's `progress.md` Current state and latest iteration readme.

Rule index — **[MUST] read the linked rule file(s) before acting in their domain** (links resolve inside `AGENTSPACE/`; all hard invariants are already in this file and enforced by scripts):

| Rule file | Read before / when |
| --- | --- |
| [plan-packages.md](rule/plan-packages.md) | creating, starting, revising or completing a plan, or writing `content/` / `content_index.md` |
| [research.md](rule/research.md) | research-plan, budget envelope, child plans, run-trial, hard interrupts or machine failure |
| [iterations.md](rule/iterations.md) | opening, updating or closing an iteration, or parallel worktree code changes |
| [modules-and-notes.md](rule/modules-and-notes.md) | editing `env.md`, enabling/disabling `data`/`utils`, writing notes, registering modules, or handoff snapshots |
| [discipline.md](rule/discipline.md) | correcting past records, cross-linking documents, committing non-script-managed ledger files, or unsure of an allowed file/heading |
| [zh-comm.md](rule/zh-comm.md) | communicating with the user in Chinese (apply its wording rules to all user-facing Chinese text) |

## Discipline

Rule levels: `[MUST]` violate = damage/irreversible · `[SHOULD]` best practice · `[MAY]` optional.

- **[MUST] Scripts only**: `plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md`, `register.md`, `.agentspace-repos` — `scripts/` only. `progress.md` and allow-listed docs are agent-maintained from templates.
- **[MUST] Confirm before creating**: top-level plans (`dev-plan`/`exp-plan`/`research-plan`) and standalone iterations are created only with user confirmation. Exception: inside an active `research-plan` with a running budget envelope, child `dev-plan`/`exp-plan` and their iterations are pre-authorized through the research controller verbs (`rule/research.md`), never via external manual lifecycle calls.
- **[MUST] Machine failure stops immediately**: on hardware/OS/filesystem/GPU failure report at once and stop the envelope — never repair the host machine (no reboot, shutdown, remount or host service restart); container restart only when `container_mode` and `allow_container_restart` are enabled in a container (`rule/research.md`).
- **[MUST] Protect the plan contract**: after pinning, `plan.md` changes only via `revise-plan.sh` on explicit user instruction naming plan and section. Hash mismatch → report, never auto-repair.
- **[MUST] Template discipline**: use plugin templates and allow-listed docs only — never invent root Markdown files, headings, columns, statuses, categories or policies.
- **[MUST] Correct historical errors on discovery**: fix contradicted facts in non-contract records in the same session with evidence (`evidence:` path/SHA). `plan.md` is always report-only to the agent. Milestone-commit; no closing gate.
- **[MUST] Commit gate**: pass `scripts/commit-check.sh` before `git commit` in a registered repo (unregistered repo registered first with confirmation).
- **[MUST] Parallel work**: parallel plans use the host agent's native worktree feature (embedded host repo: put `worktrees/` in its `.gitignore` first). A worktree does not carry `AGENTSPACE/`: call scripts and the commit gate through the project root that holds it. Merge back as one squash commit per repo per plan after absorbing mainline and retesting.
- **[MUST] Wrap-up**: update active `progress.md` Current state (next steps in bullets) and commit remaining agent-edited ledger files by path. Doctor is not a fixed step (explicit `/agentspace-doctor` only).
- **[MUST] On script errors**: never hand-edit script-managed tables; report and propose `/agentspace-doctor` after user agreement (one-time manual fix only with explicit user confirmation).
- **[MUST] Guard the user rules**: User Rules entries change only with explicit confirmation.
- **[MUST] Code hygiene**: follow agentspace-code-clean in registered repos; cleanup of existing code or history only on explicit request.
- Content documents (plan docs, progress.md, notes, env, etc.) are written from shipped templates.
- Cross-references use ids (`plan:NNNN` / `iteration_NNNN`); never link `latest`. Package paths `plan/NNNN-slug/...` are permanent and safe to reference.
- **Milestone commits**: transition scripts auto-commit their own paths in `AGENTSPACE/` (`--no-commit` / `AGENTSPACE_NO_AUTO_COMMIT=1` opts out). Agent milestones (note written · `env.md` changed · `progress.md` updates · user rule written · update applied) are committed by path by the agent; tell the user. Agent git in `AGENTSPACE/` stays inside `AGENTSPACE/`.
- Self-check: `scripts/status.sh` (deeper audits explicit). Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) except during an explicit `/agentspace-update` flow.

## User Rules

> Maintained by the user: standing rules it confirmed, one per entry, at the level of Discipline with the same `[MUST]` / `[SHOULD]` / `[MAY]` levels. Created, changed or deleted by the user only; the agent may propose one (see Discipline) and writes it only after the user confirms.

<!-- User rule entries are appended from here -->
