---
name: agentspace-mode
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-mode'); never auto-triggered. Hybrid/standalone mode and dependency whitelist control."
---

# AGENTSPACE Mode

Only when the user explicitly runs `/agentspace-mode`. Never automatic.

Two modes:
- **hybrid** (default): external data/scripts are allowed as-is (current behavior); the mode concept is otherwise absent — no constraints, doctor [13] skipped.
- **standalone**: everything the workspace runs on must be physically inside `AGENTSPACE/`; external refs need whitelist entries; small-file exemptions require explicit user confirmation.

The mode's source of truth is the `## agentspace mode` block in `AGENTSPACE/AGENTS.md` (value on the next line; `rules` follows in standalone). Sessions see it when loading AGENTS.md — zero-cost check. Only `scripts/mode.sh` rewrites it.

## Flow (MUST)

1. MUST run the hard script `bash AGENTSPACE/scripts/mode.sh` with the parsed arguments (no args = query; `--hybrid` / `--standalone` = switch; `--allow <path>` / `--deny <path>` / `--list` = whitelist).
2. **No arguments** → present the script output (current mode + one-line cue). If the mode is standalone, additionally cue the Standalone Rules verbatim (below).
3. **Natural-language whitelist request** (e.g. "this folder's contents / this script stay independent — no need to put them into agentspace") → MUST confirm the exact path(s) with the user first; for small files the exemption requires EXPLICIT user confirmation (the agent never self-decides small-file exemptions). Then run `mode.sh --allow <path>` per confirmed path.
4. **`--standalone` switch** → the script rewrites the mode block, auto-whitelists large external refs (≥ 1G, copy-unrealistic), and points to the explicit doctor. Doctor is never run automatically: present the auto-whitelist result; if the user wants a review of the remaining small-file violations, run `/agentspace-doctor` explicitly — each violation needs a user decision (integrate or exempt). After presenting, make the milestone commit (`git -C AGENTSPACE add -- AGENTS.md .agentspace-whitelist && git -C AGENTSPACE commit -m "mode: <summary>"` — the switch itself does not commit).
5. **`--hybrid` switch** → the script only switches the block, no cleanup.

## Standalone Rules (cue text — verbatim)

- Everything the workspace runs on (data / scripts / configs / artifacts) must physically live inside `AGENTSPACE/`; git tracking does not count (data/ is gitignored in full).
- An external dependency has only two legitimate paths: **integrate** (copy into `AGENTSPACE/`) or a **whitelist exemption** (`.agentspace-whitelist`).
- Large files (≥1G) referenced externally are exempt automatically (on doctor --fix / when switching to standalone).
- Small-file external refs must be integrated by default; an exemption requires explicit user confirmation — the agent never exempts on its own.
- Whitelist entries: project-root-relative or absolute path; file or directory (a directory entry covers everything under it); maintained by `scripts/mode.sh` (atomic write).
- A registered key code repo (`.agentspace-repos`) is a work **object**, not an external dependency — inherently outside the whitelist semantics (doctor [13] reports no violation for refs inside a registered repo).
- Detection and repair of violations follow doctor [13] (minor: symlinks + registry-source column; major: full path scan, run via /agentspace-doctor --major).

## Notes

- Hybrid mode: the whole mode concept is absent — do not impose standalone rules, do not reference the whitelist.
- `mode.sh --standalone` is idempotent; switching runs a doctor minor pass by design (user decision).
