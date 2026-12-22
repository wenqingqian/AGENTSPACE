# {{PROJECT_NAME}}

## Project Background

<!-- One line: what this project mainly does (what it builds or maintains, what it improves, to what effect) -->

## Experiment Environment

<!-- One line: container / conda / GPU etc.; details in AGENTSPACE/env.md -->

## Key Code Repositories

<!-- The code repos that matter to the project (path + role + key entry files/dirs). A project often has several; these are the entry points to read before starting work. -->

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
