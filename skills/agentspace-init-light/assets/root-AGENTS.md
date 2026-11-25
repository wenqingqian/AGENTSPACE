# {{PROJECT_NAME}}

## Project Background

<!-- One line: what this project mainly does (what it builds or maintains, what it improves, to what effect) -->

## Key Code Repositories

<!-- The code repos that matter to the project (path + role + key entry files/dirs). A project often has several; these are the entry points to read before starting work. -->

## AGENTSPACE

This project's task planning is managed by `AGENTSPACE/` (its own git repo, light edition): the plan module only, including base plans.

### When to read AGENTSPACE/AGENTS.md

When the conversation touches this project's **task planning, project iteration or state queries/changes** → read `AGENTSPACE/AGENTS.md` and work by its rules.

### When not to

Chat unrelated to this project, casual conversation, pure queries with no state change, and the user has not explicitly asked for AGENTSPACE.

### Hard rules

- AGENTSPACE is initialized only through an explicit command (/agentspace-init or /agentspace-init-light) — never automatically
- Index and entry state (plan.md, plan/index.md) is rewritten only by scripts under `AGENTSPACE/scripts/`; this is a light workspace (plan module only) — iterations, exp and the other workflows are unavailable; run /agentspace-update to expand it to the full workspace when they are needed
- A base plan (plan/base/) is never modified once activated; when a base plan proves unworkable or wrong, tell the user explicitly — only the user changes direction; creating or changing a base plan goes to user review: once the draft is written, end the session and let the user comment on the file
- Commit gate: before `git commit` in a registered key code repo (listed in `AGENTSPACE/.agentspace-repos`), run `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and pass; an unregistered repo is registered first (with the user's confirmation)
- Code, comment and commit-text hygiene follows the agentspace-code-clean skill (passive layer by default); cleaning up existing code or history only on the user's explicit request
- Never read plugin development data: `skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json` etc. are unrelated to the project
