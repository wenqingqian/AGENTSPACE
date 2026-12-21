---
description: "Consume a layered handoff (read, reconcile, then delete/keep/archive)."
argument-hint: "[--name <name>] [--keep|--archive]"
skills: agentspace-handoff
---

Use the `agentspace-handoff` skill (consume flow). The user invokes this command; the skill runs the list/read/consume steps internally — never ask the user to run a script.

With no `--name`, run `--list` and ask which handoff to consume. Read the file fully in order: How to resume → Objective & constraints → Current state → Session evolution → Next steps; then Decisions, Dead ends, Files & verification, References. Treat Recent window as evidence, not a document to recite. Reconcile with the workspace first (`status.sh` in AGENTSPACE mode, `git status`/`git log` standalone); the workspace wins on conflict. After reading, run `--consume --name <name>` — default deletes the file and index row; `--keep` preserves both; `--archive` moves the file to the handoff store's `archive/` directory and removes the row.

$ARGUMENTS
