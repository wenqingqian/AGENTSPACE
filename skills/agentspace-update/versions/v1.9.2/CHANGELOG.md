# AGENTSPACE v1.9.2

Upgrade from v1.9.1. Date: 2026-12-03

## Summary

- `status.sh` and `mode.sh --standalone` run `doctor.sh` again as part of their own checks: status shows the result in its overview and soft alerts, mode presents the report after the switch.
- The workspace `AGENTS.md` editions no longer write doctor as a fixed step: wrap-up is two steps (update state, milestone commit) and ends with `Doctor is not a fixed step: deeper audits are explicit (/agentspace-doctor)`; the self-check line points to explicit audits without claiming status avoids doctor.
- The doctor skill stays explicit-only for the skill and any audit, and states that status and mode may run the script as part of their own checks. Init scripts remain without a doctor self-check.

## Changes

### [Fix] Restore the status and mode doctor checks

- **What**: `scripts/status.sh` again runs `doctor.sh`, parses `== Done: N issues ==` into the overview field (`doctor 0 issues ✓` / `N issues ⚠` / `unavailable`) and adds a soft alert for a non-zero result. `scripts/mode.sh --standalone` again prints `== standalone: doctor check ==` and runs `doctor.sh` after auto-whitelisting large external references.
- **Why**: these two are the user's own inspection points — status is the workbench and the standalone switch changes external-reference rules; both may run the check as part of their work. The v1.9.1 removal was too broad.
- **Migration**: handled by step 8a (`scripts/status.sh`, `scripts/mode.sh`).

### [Fix] AGENTS.md: doctor is not a fixed automatic step

- **What**: both workspace `AGENTS.md` editions change the wrap-up rule to two steps and end with `Doctor is not a fixed step: deeper audits are explicit (/agentspace-doctor)`; the self-check line becomes `scripts/status.sh`; deeper audits are explicit — `/agentspace-doctor` on request. The text no longer says “status does not run doctor” (status may run it as its own check) and never lists doctor as a wrap-up step.
- **Why**: the user allows status and mode to call doctor automatically, but forbids the workspace rule from turning doctor into a fixed automated flow. The rule now constrains the agent flow only; it does not describe the scripts' internal checks as a required step.
- **Migration**: the AGENTS.md editions change, so run the sync line below.

bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.1/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.1/agents-md-light.md"

### [Docs] Doctor and mode skills describe the split

- **What**: the doctor skill says the skill and any audit are explicit-only, while status and mode may run the script as part of their own checks; the closing line no longer claims that no status/mode step runs doctor. The mode skill restores “the switch runs doctor.sh and presents the report”.
- **Why**: v1.9.1 wrote the opposite in both places; the documents must match the restored behavior without turning doctor into a fixed agent step.

### [Tests]

- `t59` now uses a marker doctor to prove that `status.sh` and `mode.sh --standalone` do run the check, that the AGENTS.md wrap-up line carries no `doctor.sh`, and that the doctor skill states the explicit-only skill / script-allowed-in-status-and-mode split. `t09` and `t39` keep asserting that init does not run doctor.
