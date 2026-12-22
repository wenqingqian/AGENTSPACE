# {{PROJECT_NAME}}

## Project Background

<!-- One line: what this project mainly does (what it builds or maintains, what it improves, to what effect) -->

## Key Code Repositories

<!-- The code repos that matter to the project (path + role + key entry files/dirs). A project often has several; these are the entry points to read before starting work. -->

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
