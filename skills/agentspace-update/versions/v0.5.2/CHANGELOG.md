# AGENTSPACE v0.5.2

Upgrade from v0.5.1. Date: 2026-08-07

## Summary

- **/agentspace-mode command**: workspace mode control — default hybrid (external data/scripts allowed as-is) / standalone (runtime dependencies must be physically integrated into AGENTSPACE/); switching, external-dependency whitelist management, rule cues.
- **standalone triad**: static check (doctor [13]) + behavioral discipline (AGENTS.md marker block + skill rules) + whitelist exemption (large files ≥1G exempt automatically; small-file exemptions require explicit user confirmation).
- **low-friction philosophy**: the up-front constraint = a one-line marker block in AGENTS.md (under hybrid the mode concept does not exist at all); strictness is deferred to doctor (converges on the minor surface / full on the major surface).

## Changes

### [Feature] /agentspace-mode command + skill (mode control)
**What**: New command `commands/agentspace-mode.md` + `skills/agentspace-mode/` (bilingual):
- No argument: returns the current mode; hybrid gets a light cue (one-line summary), standalone gets the full cue (Standalone rules verbatim).
- Natural-language whitelist requests (e.g. "这个文件夹保持独立, 不需要放入 agentspace"): the agent parses → confirms the exact path with the user (small-file exemptions require explicit confirmation) → `mode.sh --allow`.
- `--standalone` switch = rewrite the marker block + automatic whitelisting of large files + one doctor minor run (reports remaining small-file violations, does not handle them automatically); `--hybrid` only switches the marker, no cleanup.
**Why**: User design (0.5.2): mode constrains the external dependencies produced/introduced by the running process, not the ones at init time; the mode value is saved as workspace state (unified in later versions).
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/mode.sh` is new from assets; `AGENTSPACE/scripts/lib.sh` and `doctor.sh` are replaced from assets.
2. **New workspace file (step 8a)**: `AGENTSPACE/.agentspace-whitelist` is created from the asset template (empty, hybrid-read-only).
3. **AGENTS.md (step 8b — agent action, exact replace)**: in `AGENTSPACE/AGENTS.md`, insert before the `## 项目简介` heading the block:
   ```
   ## agentspace mode
   hybrid
   ```
   (i.e. `## agentspace mode\nhybrid\n\n` immediately before `## 项目简介`; upgraded v0.5.1 workspaces have no such block yet. Future switches are done by `scripts/mode.sh`, never by hand.)
4. **No data migration**.

### [Feature] mode.sh: switching / querying / whitelist management
**What**: `AGENTSPACE/scripts/mode.sh` — the single source of truth for mode = the `## agentspace mode` block in AGENTS.md (visible as soon as the session loads AGENTS.md, zero cost; scripts read it, mode.sh writes it). `--hybrid|--standalone` idempotent switch (inserts the block if absent, atomic write); switching to standalone automatically whitelists ≥1G external references (`WHITELIST_LARGE_BYTES`, copying is impractical) and runs doctor.sh; `--allow/--deny/--list` whitelist management (atomic write, ENVIRON argument passing). All write operations go through as_lock.
**Why**: User clarification: switching mode is not an init concern but "runtime rule injection + workspace tidying" (legacy/migration scenarios); tidying = one doctor minor run.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/mode.sh` is new from assets.

### [Feature] doctor [13]: standalone external-reference check
**What**: Enabled only in standalone (as_mode = standalone; under hybrid the whole section is skipped — the mode concept does not exist). Scan surface (minor): symlinks pointing outside AGENTSPACE + absolute-path tokens in the source/link columns registered in data.md/utils.md/register.md (the major-surface full-path scan is in the /agentspace-doctor --major skill flow). Verdict: whitelist hit → exempt; no hit → classified by size (≥1G violation + automatic exemption path; <1G violation, must be integrated or explicitly exempted by the user). `--fix` boundary: only automatically whitelists large-file references; small files/symlinks are not handled automatically. Whitelist hygiene: stale entries (target does not exist) are reported, not deleted; small-file entries get a "requires explicit user confirmation" note.
**Why**: "light up-front constraints, strictness deferred" — violation discovery and repair are governed by doctor, adding no high-friction constraint that would make the agent check the whitelist on every access.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/doctor.sh` is replaced from assets.

### [Addition] lib.sh mode and whitelist helpers
**What**: `as_mode()` (reads the marker block, defaults to hybrid when absent) / `as_whitelisted()` (relative to the project root or absolute path; a directory entry covers everything beneath it) / `as_external_refs()` (external-reference minor-surface scan) / `add_whitelist_entry()` / `remove_whitelist_entry()` (atomic write, ENVIRON argument passing) + `WHITELIST_LARGE_BYTES` (1G, single-source constant). Shared by mode.sh and doctor.sh — no duplicate implementations (script pattern discipline).
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/lib.sh` is replaced from assets.

### [Addition] AGENTS.md template marker block + .agentspace-whitelist template
**What**: The asset AGENTS.md gains a two-line block `## agentspace mode` + `hybrid` before `## 项目简介` (new workspaces default to hybrid); new asset file `.agentspace-whitelist` (comment header explaining semantics, no entries). architecture.json syncs files (whitelist + mode.sh) and sections (agentspace mode).
**Migration**:
1. **Asset-side (handled by step 8a/8b — see the command block above)**: templates ship with init; upgraded workspaces get the block via 8b.

### No structural changes
- plan/iterations/notes/utils/tests/data/examples/register/handoff schemas unchanged; AGENTS.md gains a two-line marker block (covered by 8b); a new empty whitelist file (8a); the t13 replay table extended (8a whitelist copy + 8b marker-block anchor).
