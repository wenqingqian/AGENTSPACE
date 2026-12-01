# AGENTSPACE v1.8.0

Upgrade from v1.7.4. Date: 2026-12-01

## Summary

- A discovered historical error is corrected on the spot: when a ledger record contradicts verifiable current facts (code, commits, `env.md`, current index rows, a newer authoritative document), the agent corrects or deletes the wrong statement in the same session, records the evidence in a `corrected:` line, and milestone-commits — no closing gate at plan or exp close.
- The rule protects what must not move: an active `plan/base/` file is never edited (reported to the user), a plan-document statement or a user rule changes only with the user's confirmation, and the correction line carries its verifying source.
- Doctor reports a `corrected:` line without `(evidence: …)` as a hint only; it never blocks and never edits the record. The daily and doctor skills document the protocol; a regression pins the contract.

## Changes

### [Addition] Historical knowledge correction on discovery

- **What**: the workspace `AGENTS.md` (full and light) gains the `[MUST] Correct historical errors on discovery` rule: definition (verifiable contradiction, not "old but true at the time"), the smallest-edit action (correct or delete the wrong statement), the provenance line (`- <date> corrected: <what changed> (evidence: <sha / path / document>)`, or a `> correction: …` line when the document has no Log/Related section), and the guard rails (active `plan/base/` untouched and reported; plan-document statements and user rules only with the user's confirmation; finish with the normal milestone commit, no extra gate). The daily skill carries the operative one-liner in both editions; the doctor skill records that corrections belong to the daily flow and that a missing evidence suffix is a hint only. `doctor.sh` scans plan, iteration and note documents for `corrected:` lines and reports one without `evidence:` as a `[hint]` (exit code unchanged). New `tests/t49-history-correction.sh` pins the rule in both AGENTS editions and both daily-skill editions, the doctor hint, and the green exit.
- **Why**: records accumulate statements that later code, commits, environment changes or newer documents prove wrong; without a rule the agent copies them forward or waits for a closing gate, which overloads every session. The user's direction is explicit: a discovered historical error is corrected or deleted on the spot.
- **Migration**:
  1. **AGENTS.md**: synced from the asset (the new rule line under Discipline; no schema change, no table change):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.4/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.4/agents-md-light.md"
```

  2. Nothing else changes: scripts, templates, entry files and the structural schema are the v1.7.4 ones; no paths move, no module changes. Existing workspaces start using the rule as soon as the synced AGENTS.md is read; a document corrected later carries its own `corrected:` line, so no retroactive rewrite of history is required.
  3. The doctor hint appears only when a correction line lacks its evidence suffix — a formatting reminder, never a failure.
