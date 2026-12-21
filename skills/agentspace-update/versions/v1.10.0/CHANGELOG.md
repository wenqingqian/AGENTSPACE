# AGENTSPACE v1.10.0

Upgrade from v1.9.4. Date: 2026-12-22

## Summary

- Handoffs become layered context checkpoints: curated resume sections plus a mechanically extracted recent transcript window, four token profiles (compact 12k, standard 20k, deep 24k default, max 30k), draft/check/finalize gates and optional `--keep`/`--archive` consumption (default deletes).
- `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or the `agentspace-handoff` skill by name where commands are unavailable) are the user-facing entries; the extractor and lifecycle stay internal, and standalone `.handoff/` mode joins the AGENTSPACE adapter.
- The deployed handoff script, template, lib helpers and `.gitignore` move to the layered format through the managed-asset update; doctor and resume guidance move on the plugin side; no schema, path or module changes.
- The handoff benchmark track and the report-only benchmark note are development-only additions.

## Changes

### [Addition] Layered deep handoff checkpoint

- **What**: `AGENTSPACE/scripts/handoff.sh` gains `--produce --draft`, `--check --strict`, `--finalize` and `--consume --archive`; `AGENTSPACE/templates/handoff.md` becomes a layered document with front matter (`profile`, `budget`, `source`, event/token counts), curated sections (`How to resume`, `Project context`, `Objective & constraints`, `Current state`, `Session evolution`, `Decisions & rationale`, `Dead ends / do not retry`, `This session`, `Next steps`, `Open questions`, `Files & verification`, `References`) and a budgeted `Recent window (mechanically extracted, budgeted)`; profiles are `compact` 12k, `standard` 20k, `deep` 24k (default) and `max` 30k with `--budget N` override; drafts live under `handoff/.drafts/` and are neither listed nor indexed until `--finalize`; `--archive` moves a consumed file to `handoff/archive/` and removes its index row, refusing an existing archive target without touching the handoff; `scripts/lib.sh` `as_fill_template` supplies the new profile/source placeholders. The wrapper-path `handoff_extract.py` resolves the latest local ZCode session for the current directory when no source flag is given and falls back to agent-authored sections when none exists; `--session`, `--db` and `--transcript` override or pin the source. A standalone entry `skills/agentspace-handoff/scripts/handoff.sh` resolves the core, template and extractor and defaults to `./.handoff` outside a workspace.
- **Why**: One-shot snapshots lost the reasoning and recent evidence a new session needs; layering a curated summary over a mechanically extracted transcript window keeps the checkpoint resumable while the workspace remains the source of truth.
- **Migration**:
  1. (handled by step 8a) `AGENTSPACE/scripts/handoff.sh`, `AGENTSPACE/scripts/lib.sh`, `AGENTSPACE/templates/handoff.md` and `AGENTSPACE/.gitignore` (managed region adds `handoff/.drafts/` and `handoff/archive/`) are replaced from the plugin assets; no manual action is required.
  2. Existing `AGENTSPACE/handoff/index.md` rows and handoff files keep their format and remain readable and consumable. No schema, path or module change; `handoff/archive/` is created on demand by `--archive`.
  3. (handled by step 8c) `AGENTSPACE/.agentspace-version.json` and `AGENTSPACE/.agentspace-architecture.json` move to 1.10.0.

### [Docs] Command-level handoff interface

- **What**: `/agentspace-handoff-produce` and `/agentspace-handoff-consume` are the command entries (or the `agentspace-handoff` skill by name on hosts without commands); the skill runs the wrapper, extractor and lifecycle internally. Produce writes a draft, fills the curated sections, runs `--check --strict` and `--finalize`; consume reads the curated sections in order, treats the `Recent window` as evidence, reconciles with the workspace, then deletes, keeps or archives the handoff. The main `agentspace` skill offers consume instead of auto-consuming; `agentspace-doctor` reads curated sections fully and searches `Recent window` only when a claim needs exact evidence.
- **Why**: Users should never invoke internal scripts, and consuming a checkpoint should reconcile against the current workspace before removing it.
- **Migration**: plugin-side only; no workspace file, schema or command needs editing.

### [Dev] Handoff benchmark track and release-gate note

- **What**: `benchmark/` gains a handoff track (shared Session A plus compact and handoff Session B arms, session-only brief, checkpoint bytes/SHA and skill-provenance metrics, two handoff tasks); `new-version.sh` reminds new release lines `x.y` to run `benchmark/run-bench.sh --if-due`, and `verify-release.sh` [19] prints a report-only benchmark-due note; `tests/t40-handoff-deep.sh` covers layered handoff, default source resolution, agent fallback, archive ignore/overwrite protection and the ZCode DB adapter; `tests/t60-benchmark.sh` covers the synthetic benchmark harness (no model calls).
- **Why**: The handoff path needs a measurable release-line benchmark without making a long model run a hard release-gate blocker.
- **Migration**: development tooling and tests only; no workspace action required.
