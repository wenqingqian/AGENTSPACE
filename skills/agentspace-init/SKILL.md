---
name: agentspace-init
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-init'); never auto-triggered. Initialize the full AGENTSPACE workspace (plan packages, iterations, notes)."
---

# AGENTSPACE Initialization Flow

Only proceed when the user explicitly executes `/agentspace-init`. Under no other circumstances (including "this project looks like it needs management") should you initialize.

## Steps

1. **Guard**: `./AGENTSPACE/` already exists → do not re-initialize. Run `AGENTSPACE/scripts/status.sh` to report current status, then stop.

2. **Run initialization script** (relative to this SKILL.md's directory):
   ```bash
   bash skills/agentspace-init/scripts/init-agentspace.sh
   ```
   The script: creates `AGENTSPACE/` and copies all templates and scripts → `git init` inside AGENTSPACE/ with first commit → creates root AGENTS.md from template if absent (if present, does not overwrite and notifies).

3. **When root AGENTS.md already exists**: do not overwrite. Ask the user whether to append the following guidance block (marked for future identification); only append with user consent:
   ```markdown
   <!-- AGENTSPACE -->
   ## AGENTSPACE

   This project's plans and iteration state are managed by `AGENTSPACE/` (its own git repo): plan packages (`dev-plan`, `exp-plan` and `research-plan`), iterations, environment, notes and handoff.

   ### When to read AGENTSPACE/AGENTS.md

   When the conversation touches this project's **plans, experiments, code changes, project iteration or state queries/changes** → read `AGENTSPACE/AGENTS.md` first and work by its rules.

   ### When not to

   Chat unrelated to this project, casual conversation, pure queries with no state change, and the user has not explicitly asked for AGENTSPACE.

   ### Hard rules

   - AGENTSPACE is initialized only through the explicit `/agentspace-init` command — never automatically
   - Index and entry state (plan.md, iterations.md, notes.md and the index.md files) is rewritten only by scripts under `AGENTSPACE/scripts/`
   - A plan is a package under `plan/NNNN-slug/` (fixed path, never moved) with required `plan.md`, `progress.md`, `content_index.md` and fixed `content/` categories; `plan/index.md` is the source of truth for status and Parent topology and root `plan.md` is a script-built tree view
   - `plan.md` is user-owned: after `start-plan.sh` pins its hash, never edit it automatically; only an explicit user instruction naming the plan and section may change it through `revise-plan.sh`
   - Experiment goals are `exp-plan` packages; research goals combining experiments with engineering work use `research-plan` with a budget envelope (its child plans are handled only by its loop). Never touch a host machine to repair hardware/OS faults: report and stop (`rule/research.md`); there is no standalone exp or base-plan module
   - Commit gate: before `git commit` in a registered key code repo (listed in `AGENTSPACE/.agentspace-repos`), run `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and pass
   - Code, comment and commit-text hygiene follows agentspace-code-clean; cleanup of past code or history only on explicit request
   - Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) unless the explicit `/agentspace-update` flow requires it
   <!-- /AGENTSPACE -->
   ```

4. **Workspace analysis (lightweight)**: familiarize with the workspace first, without deep reading:
   - Top-level directory overview (distinguish code repos / docs / data / config)
   - Find all git repos: `find . -maxdepth 2 -name .git` (exclude AGENTSPACE/), record paths and recent commits
   - Each repo's README / dependency files (package.json, requirements.txt, pyproject.toml, go.mod, Cargo.toml, etc.), roughly determine what each repo does
   - Present a brief inventory (repo + one-line description) for the next step

5. **Proactively ask three questions** (may use AskUserQuestion to collect all at once; for any unanswered, leave placeholder comments — never fabricate):
   1. **goal**: what the project mainly does — implement/maintain what feature, optimize what, achieve what effect
   2. **code runtime environment**: how to run code — container / conda / GPU / key dependencies and startup commands
   3. **key code repositories**: Workspaces often contain multiple repos. Ask the user to identify project-critical repos and existing relevant code files within them (these are the objects for deep analysis in the next step) — **including repos located OUTSIDE the project root**. The find above only sees the project tree, so ask for external paths explicitly

6. **Deep analysis of key code repositories** (only for repos/files confirmed in the previous step): read README, directory structure, entry files, core modules and dependencies; understand each key repo's responsibility, key paths, and entry points. Goal: accurately describe project background and key file inventory — no need to read code line by line.

7. **Persist to files (confirm content with user first)**:
   - Root AGENTS.md **new** (from template): fill in Project Background (goal), Experiment Environment (one-liner, see env.md), Key Code Repositories (path + responsibility + key entry files/directories)
   - Root AGENTS.md **already exists** (only write within confirmed append block; nothing outside the block): goal and key repos go into `AGENTSPACE/AGENTS.md` "Project Overview" and "Host Repositories"
   - Always update: `AGENTSPACE/env.md` experiment environment table (container / conda / GPU / key deps) and `AGENTSPACE/AGENTS.md` Project Overview / Host Repositories
   - **Register key repos** (each registration needs explicit user consent — never self-register): `bash AGENTSPACE/scripts/repos.sh --add <path>`. When the workspace nests inside a host repo, propose the host by default (user may decline); external repos register by absolute path. State lives in `AGENTSPACE/.agentspace-repos` — repos.sh only, never hand-edited. Note the detected form in the report: nested (host shields AGENTSPACE/ via .gitignore, step 8) vs separate (no shield needed)

8. **Host .gitignore**: ask the user whether to add `AGENTSPACE/` to the host repo's .gitignore (recommended, to prevent host git from tracking the nested repo); only modify with consent.

9. **Report**: what files were created, first commit, workspace analysis results (repo inventory), where the three questions were persisted; next step suggestion: start the first plan package from the key code repositories' entry files with `AGENTSPACE/scripts/new-plan.sh "title" [--kind dev|exp]`.

## Boundaries

- Only initialize; do not perform any plan/iteration operations for the user
- Except for "appending AGENTSPACE guidance block" (with confirmation), do not modify existing files in the project root; newly created root AGENTS.md is filled directly based on the three questions
- Unanswered questions leave placeholder comments — never fabricate
- Git operations limited to inside AGENTSPACE/
