# {{PROJECT_NAME}}

## Project Background

<!-- One line: what this project mainly does (what it builds or maintains, what it improves, to what effect) -->

## Experiment Environment

<!-- One line: container / conda / GPU etc.; details in AGENTSPACE/tests.md -->

## Key Code Repositories

<!-- The code repos that matter to the project (path + role + key entry files/dirs). A project often has several; these are the entry points to read before starting work. -->

## AGENTSPACE

This project's experiments and iteration state are managed by `AGENTSPACE/` (its own git repo): plan (tasks), iterations (code-change iterations), exp (experiment records), utils (reusable tools), tests (environment and tests), notes (knowledge).

### When to read AGENTSPACE/AGENTS.md

When the conversation touches this project's **experiments, code changes, project iteration or state queries/changes** → read `AGENTSPACE/AGENTS.md` first and work by its rules (it leads you to the entry files such as `tests.md` and `iterations.md`).

### When not to

Chat unrelated to this project, casual conversation, pure queries with no state change, and the user has not explicitly asked for AGENTSPACE.

### Hard rules

- AGENTSPACE is initialized only through the explicit `/agentspace-init` command — never automatically
- Index and entry state (plan.md, iterations.md, exp.md, the index.md files) is rewritten only by scripts under `AGENTSPACE/scripts/`; an exp is enrolled only when the user asks for /agentspace-exp (the command or the skill of the same name) or confirms a proposal — one exp = one goal; follow-up rounds under the same goal fold into the open exp, a closed one is reopened via reopen-exp.sh first, never a new exp for them; design alignment: agentspace-better-exp; reports: agentspace-better-exp-report
- A base plan (plan/base/) is never modified once activated; when a base plan proves unworkable or wrong, tell the user explicitly — only the user changes direction; creating or changing a base plan goes to user review: once the draft is written, end the session and let the user comment on the file
- Commit gate: before `git commit` in a registered key code repo (listed in `AGENTSPACE/.agentspace-repos`), run `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and pass; an unregistered repo is registered first (with the user's confirmation)
- Code, comment and commit-text hygiene follows the agentspace-code-clean skill (passive layer by default); cleaning up existing code or history only on the user's explicit request
- Never read plugin development data: `skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json` etc. are unrelated to the project
