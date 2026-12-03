---
description: "Produce a one-shot AGENTSPACE handoff for the next session."
argument-hint: "[--name <name>] [--description <text>]"
skills: agentspace-handoff
---

Use the `agentspace-handoff` skill (produce flow) to write a one-shot session handoff into `AGENTSPACE/handoff/`.

Produce flow: update the persistent docs first (iteration readme Current state · next steps) and take a `status.sh` snapshot. Pick a semantic name — the next session remembers the handoff by that name. Never use `xxx-2` suffixes; conflicts are refused. Then run `AGENTSPACE/scripts/handoff.sh --produce --name <name> [--description <text>]` and fill the generated file's content sections.

$ARGUMENTS
