---
description: "Produce a command-driven layered 20-30k context handoff for the next session."
argument-hint: "[--name <name>] [--description <text>]"
skills: agentspace-handoff
---

Use the `agentspace-handoff` skill (produce flow). The user invokes this command; the skill runs every script below internally — never ask the user to run one.

Produce flow: update persistent state first (iteration readme Current state · next steps + status.sh snapshot; standalone: git state). Pick a semantic name — conflicts are refused, never auto-renamed. Run the skill wrapper with `--produce --draft` (default `deep`); the extractor fills the Session evolution timeline and the verbatim Recent window from the local transcript (or `--transcript`/agent-authored fallback). Fill every curated section, then `--check --draft --strict`, then `--finalize` (re-checks, moves the draft, writes the index row). Commit `handoff/index.md` in AGENTSPACE mode; tell the user only that the next session starts with `/agentspace-handoff-consume --name <name>`. Do not use platform compact.

$ARGUMENTS
