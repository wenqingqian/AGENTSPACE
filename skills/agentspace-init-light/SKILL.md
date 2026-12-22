---
name: agentspace-init-light
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-init-light'); never auto-triggered. Initialize a plan-only light AGENTSPACE workspace with dev-plan and exp-plan packages."
---

# AGENTSPACE Initialization Flow (Light)

Only proceed when the user explicitly executes `/agentspace-init-light`. Under no other circumstances (including "this project looks like it needs management") should you initialize.

A light workspace manages plan packages only: `plan.md` + `plan/` with `todo/` and `done/` package directories for `dev-plan` and `exp-plan`. The full `scripts/` + `templates/` set is deployed, so every plan-side script works; module-bound scripts (iterations, register, handoff) refuse with an actionable message. Expansion to a full workspace later goes through `/agentspace-update` — never by hand-copying module files.

## Steps

1. **Guard**: `./AGENTSPACE/` already exists → do not initialize (light or full). Run `AGENTSPACE/scripts/status.sh` to report current status, then stop.

2. **Run initialization script** (relative to this SKILL.md's directory):
   ```bash
   bash skills/agentspace-init-light/scripts/init-agentspace-light.sh
   ```
   The script: creates `AGENTSPACE/` with ONLY the plan module (plan.md, plan/{index.md,todo,done}) plus the shared scripts/, templates/ and config files → light AGENTS.md with the `## agentspace edition: light` marker → `git init` inside AGENTSPACE/ with first commit → creates root AGENTS.md from the light template if absent (if present, does not overwrite and notifies) → runs doctor self-check.

3. **When root AGENTS.md already exists**: do not overwrite. Ask the user whether to append the following guidance block (marked for future identification); only append with user consent:
   ```markdown
   <!-- AGENTSPACE (light) -->
   ## AGENTSPACE

   This project's plans are managed by `AGENTSPACE/` (its own git repo, light edition): plan packages only (`dev-plan`, `exp-plan` and `research-plan`).

   ### When to read AGENTSPACE/AGENTS.md

   When the conversation touches this project's **plans, experiments or state queries/changes** → read `AGENTSPACE/AGENTS.md` and work by its rules.

   ### When not to

   Chat unrelated to this project, casual conversation, pure queries with no state change, and the user has not explicitly asked for AGENTSPACE.

   ### Hard rules

   - AGENTSPACE is initialized only through an explicit command (`/agentspace-init` or `/agentspace-init-light`) — never automatically
   - Entry and index state (`plan.md`, `plan/index.md`) is rewritten only by scripts under `AGENTSPACE/scripts/`; this light workspace has the plan module only — iterations, env, notes, register and handoff are unavailable until `/agentspace-update`
   - A plan is a package under `plan/NNNN-slug/` (fixed path, never moved) with required `plan.md`, `progress.md`, `content_index.md` and fixed `content/` categories; `plan/index.md` holds Status and Parent topology
   - `plan.md` is user-owned: after `start-plan.sh` pins its hash, never edit it automatically; only an explicit user instruction naming the plan and section may change it through `revise-plan.sh`
   - Experiment goals are `exp-plan` packages and enveloped research loops are `research-plan` packages (child plans belong to their parent loop only); there is no standalone exp or base-plan module
   - Commit gate: before `git commit` in a registered key code repo, run `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and pass
   - Code, comment and commit-text hygiene follows agentspace-code-clean; cleanup of past code or history only on explicit request
   - Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) unless the explicit `/agentspace-update` flow requires it
   <!-- /AGENTSPACE -->
   ```

4. **Workspace analysis (lightweight)**: familiarize with the workspace first, without deep reading:
   - Top-level directory overview (distinguish code repos / docs / data / config)
   - Find all git repos: `find . -maxdepth 2 -name .git` (exclude AGENTSPACE/), record paths and recent commits
   - Each repo's README / dependency files (package.json, requirements.txt, pyproject.toml, go.mod, Cargo.toml, etc.), roughly determine what each repo does
   - Present a brief inventory (repo + one-line description) for the next step

5. **Proactively ask two questions** (may use AskUserQuestion to collect both at once; for any unanswered, leave placeholder comments — never fabricate):
   1. **goal**: what the project mainly does — implement/maintain what feature, optimize what, achieve what effect
   2. **key code repositories**: Workspaces often contain multiple repos. Ask the user to identify project-critical repos and existing relevant code files within them — **including repos located OUTSIDE the project root**. The find above only sees the project tree, so ask for external paths explicitly
   (No runtime-environment question: a light workspace has no env.md — if the user volunteers environment info, record it in the Project Overview / Project Background one-liner.)

6. **Deep analysis of key code repositories** (only for repos/files confirmed in the previous step): read README, directory structure, entry files, core modules and dependencies; understand each key repo's responsibility, key paths, and entry points. Goal: accurately describe project background and key file inventory — no need to read code line by line.

7. **Persist to files (confirm content with user first)**:
   - Root AGENTS.md **new** (from the light template): fill in Project Background (goal) and Key Code Repositories (path + responsibility + key entry files/directories)
   - Root AGENTS.md **already exists** (only write within the confirmed append block; nothing outside the block): goal and key repos go into `AGENTSPACE/AGENTS.md` "Project Overview" and "Host Repositories"
   - Always update: `AGENTSPACE/AGENTS.md` Project Overview / Host Repositories
   - **Register key repos** (each registration needs explicit user consent — never self-register): `bash AGENTSPACE/scripts/repos.sh --add <path>`. When the workspace nests inside a host repo, propose the host by default (user may decline); external repos register by absolute path. State lives in `AGENTSPACE/.agentspace-repos` — repos.sh only, never hand-edited. Note the detected form in the report: nested (host shields AGENTSPACE/ via .gitignore, step 8) vs separate (no shield needed)

8. **Host .gitignore**: ask the user whether to add `AGENTSPACE/` to the host repo's .gitignore (recommended, to prevent host git from tracking the nested repo); only modify with consent.

9. **Report**: what files were created, first commit, workspace analysis results (repo inventory), where the answers were persisted; next steps — start the first plan from the key repos' entry files (`AGENTSPACE/scripts/new-plan.sh "<title>" [--kind dev|exp]`), and state explicitly that iterations/env/notes/register/handoff — and the on-demand data/utils modules — are NOT initialized. When the project needs them, run `/agentspace-update` (expansion preserves all plan data and user content).

## Boundaries

- Only initialize; do not perform any plan operations for the user
- Except for "appending the AGENTSPACE (light) guidance block" (with confirmation), do not modify existing files in the project root; newly created root AGENTS.md is filled directly based on the two questions
- Unanswered questions leave placeholder comments — never fabricate
- Never hand-create module files (such as iterations.md) to "temporarily" use a module — expansion goes through /agentspace-update only
- Git operations limited to inside AGENTSPACE/
