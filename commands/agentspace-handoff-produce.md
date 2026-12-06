---
description: "Produce a layered 20-30k context handoff draft for the next session."
argument-hint: "[--name <name>] [--description <text>] [--profile deep|standard|compact|max] [--session <id> | --transcript <path>]"
skills: agentspace-handoff
---

Use the `agentspace-handoff` skill (produce flow). Run from the project root; the skill wrapper uses `AGENTSPACE/` when present, otherwise `./.handoff`.

Produce flow: update persistent state first (iteration readme Current state · next steps + status.sh snapshot; standalone: git state). Pick a semantic name — conflicts are refused, never auto-renamed. Run the wrapper with `--produce --draft`; the extractor fills the Session evolution timeline and the verbatim Recent window from the ZCode session (or `--transcript`/agent-authored fallback). Fill every curated section, then `--check --draft --strict`, then `--finalize` (which re-checks, moves the draft, and writes the index row). Commit `handoff/index.md` in AGENTSPACE mode; tell the user the next session starts with `/agentspace-handoff-consume --name <name>`.

$ARGUMENTS
