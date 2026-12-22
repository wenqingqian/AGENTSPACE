# AGENTSPACE v2.0.1

Upgrade from v2.0.0. Date: 2026-12-22

## Summary

- Fix plan validator and lifecycle contradictions: fresh `exp-plan` packages can start with empty `Rounds` and `Verification` tables, `.DS_Store` files and lowercase `todo` words no longer cause false placeholder/unregistered-file failures, and plan packages can be created when `plan/todo` is missing.
- Tighten `revise-plan.sh`: only `plan/todo` packages with `progress.md` `status: active` can be revised, and both the new `plan.md` and updated `revisions.md` are validated before commit to disk (with rollback on failure). Completed (`done`) packages are read-only.
- Align workspace `AGENTS.md` wrap-up and cross-reference wording with the templates and scripts (both full and light editions).
- Guard `update-assets.sh normalize-index` so it only calls `fix-plan-index.sh` when that script exists in the workspace.
- Plugin-side additions (no workspace file change): a `v1-to-v2` continuation tool (`scripts/v1-to-v2.sh` and `scripts/v1_to_v2.py` in the update skill) for carrying unfinished v1.x work into v2 with tag and bundle backups, and the Kimi plugin manifest now declares `commands` (`./commands/`) and validates plugin `hooks` fields.

## Changes

### [Fix] Validator phase rules, placeholder matching and content scan

- **What**: In workspace scripts, `scripts/plan-check.py` now enforces non-empty `Rounds` only at `complete` when status is `done`, allows an empty `Verification` table at `ready` (checking acceptance-criteria coverage only at `complete`), exempts `.DS_Store` under `content/` from the unregistered-file check, and matches `TODO`/`TBD` placeholders case-sensitively. `templates/plan-progress-exp.md` gains an explanatory HTML comment under `## Rounds` (comments are stripped by the validator).
- **Why**: v2.0.0 forced users to fabricate a round result or verification row before an `exp-plan` could start, treated ordinary lowercase `todo` prose as an unfilled placeholder, and flagged macOS `.DS_Store` files as unregistered content.
- **Migration**: `AGENTSPACE/scripts/plan-check.py` and `AGENTSPACE/templates/plan-progress-exp.md` are plugin-managed files replaced from the installed plugin assets by update flow step 8a (`update-assets.sh replace`). No hand-written text edit is needed; do not repeat the edit after 8a. Their sections, columns and frontmatter keys are unchanged.

### [Fix] Plan package creation and contract revision safety

- **What**: `scripts/new-plan.sh` creates `plan/todo` and `plan/done` before moving the staged package into place. `scripts/revise-plan.sh` only targets packages under `plan/todo/` whose `progress.md` carries `status: active`, stages both the revised `plan.md` and the appended `R-N` entry in `revisions.md`, runs `plan-check.py validate --phase ready` on the staged pair, and rolls both back (removing a newly created `revisions.md`) on validation failure; `plan/index.md` hashes are updated only after validation passes.
- **Why**: `new-plan.sh` failed with a move error on a workspace missing `plan/todo`, and `revise-plan.sh` could rewrite a closed `done` package or fail on the first revision without restoring the original file.
- **Migration**: `AGENTSPACE/scripts/new-plan.sh` and `AGENTSPACE/scripts/revise-plan.sh` are handled by step 8a (`update-assets.sh replace`). No manual edit and no path retirement or reference rewrite is needed. Existing plan packages are untouched.

### [Fix] Workspace AGENTS.md wrap-up and cross-reference wording

- **What**: Both `AGENTS.md` editions update the wrap-up rule to say updating `Current state` (with next steps as bullets) instead of referencing a non-existent `Next actions` section, and align the cross-reference rule with actual script behavior (use ids such as `plan:NNNN`, never `latest` or hardcoded `plan/todo` paths; relative links to fixed locations like `iterations/iteration_NNNN/readme.md` are allowed). The light edition also drops a duplicated milestone-commit line.
- **Why**: the v2.0.0 rule text pointed at a `Next actions` section the template does not define and contradicted the relative links the scripts write.
- **Migration**: run the AGENTS.md sync line below (with baselines from the v2.0.0 archive; user-owned and custom sections and workspace-added lines are preserved). Do not edit `AGENTS.md` by hand. Verification in step 6.7 uses `--synced` with both baseline files from the sync line.

bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v2.0.0/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v2.0.0/agents-md-light.md"

### [Fix] Safe normalize-index when fix-plan-index.sh is absent

- **What**: The update skill script `update-assets.sh` (`cmd_normalize_index`) only runs `fix-plan-index.sh` when `$WS/scripts/fix-plan-index.sh` exists in the target workspace; `skills/SKILL-TAXONOMY.md` also clarifies that the deprecated parallel skill's frontmatter description is an anti-auto-trigger routing label while explicit user overrides are governed by the skill body's gate.
- **Why**: v2 workspaces intentionally do not ship `fix-plan-index.sh`, so calling it unconditionally broke `normalize-index` during updates. These files live in the plugin's update skill, not in the user workspace.
- **Migration**: plugin-side only; `AGENTSPACE/` receives no file from this block beyond the step 8a script replacements already listed above.

### [Addition] v1-to-v2 continuation tool, Kimi commands registration and routing metadata

- **What**: Adds `skills/agentspace-update/scripts/v1-to-v2.sh` and `v1_to_v2.py` (plugin-directory tools, not workspace scripts), wires `skills/agentspace-update/SKILL.md` Step 1 cross-major preflight STOP guidance to offer `--dry-run` preview and confirmed `--in-place` / `--export` continuation, adds `"commands": "./commands/"` to `kimi.plugin.json` (and `commands`/`hooks` contract checks in release verification), and records the user-visible notes in both READMEs. Version numbers of all plugin manifests and `.agentspace-version.json` / `.agentspace-architecture.json` are bumped to `2.0.1` by the standard release/update version steps.
- **Why**: users on v1.x ledgers previously had no supported path to carry unfinished work into the v2 layout short of starting from an empty ledger; Kimi plugin installs did not expose the bundled slash commands without `commands` declared.
- **Migration**: no change to files under `AGENTSPACE/` from this block: the continuation scripts ship inside the plugin directory, the `.agentspace-version.json` and `.agentspace-architecture.json` marker updates are written by step 8c (`update-version.sh`) after asset replacement, and existing v2.0.0 workspaces do not run v1-to-v2. Plugin manifest changes take effect for the plugin installation itself (reinstall/reload of the plugin), not through the workspace update.
