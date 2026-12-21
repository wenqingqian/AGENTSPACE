---
description: "Produce a layered 12-30k context handoff (default 24k) for the next session."
argument-hint: "[--name <name>] [--description <text>] [--profile compact|standard|deep|max] [--budget <tokens>]"
skills: agentspace-handoff
---

Use the `agentspace-handoff` skill (produce flow). The user invokes this command; the skill runs every script below internally — never ask the user to run one.

Produce flow: update persistent state first (iteration readme Current state · next steps + status.sh snapshot; standalone: git state). Pick a semantic name — conflicts are refused, never auto-renamed. Run the skill wrapper with `--produce --draft` (default `deep`); the extractor attempts to resolve the latest local session and fill the Session evolution timeline and budgeted Recent window (or accepts `--transcript`); with no available source, fill both sections from the session record. Fill every curated section, then `--check --draft --strict`, then `--finalize` (re-checks, moves the draft, writes the index row). Commit `handoff/index.md` in AGENTSPACE mode; tell the user only that the next session starts with `/agentspace-handoff-consume --name <name>` (or the skill by name). Do not use platform compact.

$ARGUMENTS
