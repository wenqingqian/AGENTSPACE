# AGENTSPACE v1.9.1

Upgrade from v1.9.0. Date: 2026-12-03

## Summary

- Doctor is explicit-only end to end: no daily path runs the script. The wrap-up rule, `status.sh`, `mode.sh --standalone` and both init scripts no longer invoke it; only `/agentspace-doctor` or a direct user request does.
- Both workspace `AGENTS.md` editions state the rule (wrap-up and self-check lines), the doctor skill no longer calls the script a “wrap-up gate”, and script error messages point to the user and the explicit command instead of telling the agent to run doctor.
- The only remaining script-level doctor calls are inside the explicit `/agentspace-update` transaction (preflight and convergence check), which the user starts explicitly.

## Changes

### [Fix] Remove every automatic doctor call from the daily paths

- **What**: the workspace `AGENTS.md` editions (full and light) change the `[MUST] Wrap-up` rule to two steps — update the current state, then milestone-commit — and add “Doctor is explicit-only: never automatic, including wrap-up”; `On script errors` now says report the error and propose `/agentspace-doctor`, running it only after the user agrees; the `Self-check` line says `scripts/status.sh` (status does not run doctor) and that doctor runs only on the user's request. `status.sh` no longer executes `doctor.sh` (the overview field is the fixed label `doctor explicit`, and the soft-alerts block has no doctor entry). `mode.sh --standalone` no longer runs doctor; it prints `Next: doctor is explicit-only — run /agentspace-doctor when you want to review the remaining references`. Both init scripts replace the `== Self-check (doctor) ==` block with `Verification is explicit: run /agentspace-doctor (or scripts/doctor.sh) when you want a full audit.` Error messages in `complete-exp.sh`, `new-base-plan.sh` and `reopen-exp.sh` no longer instruct the agent to run doctor.
- **Why**: the skill said “never automatic”, but the workspace rule and several scripts made doctor run on every wrap-up, every status render, every standalone switch and every init. The user asked for a strict explicit-only doctor; the contradiction was in the documents and scripts, not in the skill text.
- **Migration**: step 8a replaces `scripts/status.sh`, `scripts/mode.sh`, `scripts/complete-exp.sh`, `scripts/new-base-plan.sh`, `scripts/reopen-exp.sh`; the two init scripts are plugin-side and apply to new workspaces. The AGENTS.md editions change, so run the sync line below.

bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.0/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.0/agents-md-light.md"

### [Docs] Doctor and mode skills follow the rule

- **What**: `skills/agentspace-doctor/SKILL.md` and its Chinese edition say the skill never runs as part of wrap-up or any daily step and that the script is explicit-only too — no automatic caller runs it; the closing line no longer calls `doctor.sh` the wrap-up gate. `skills/agentspace-mode/SKILL*.md` says the standalone switch only auto-whitelists large references and then points to the explicit doctor.
- **Why**: leaving “doctor.sh stays the wrap-up gate” in the doctor skill would keep the contradiction even after the scripts were fixed.

### [Tests]

- `t09` now checks that init does **not** run doctor (no `Self-check (doctor)`, no `snapshot: HEAD`, no `Done:` summary), points to the explicit command, and that an explicit doctor run is still green. `t39` drops the light-init self-check assertion and checks the explicit-verification line. New `t59-doctor-explicit-only.sh` replaces `doctor.sh` with a marker script and proves `status.sh` and `mode.sh --standalone` never reach it, checks both AGENTS.md editions and the doctor skill text, and checks that neither init script executes the doctor.
