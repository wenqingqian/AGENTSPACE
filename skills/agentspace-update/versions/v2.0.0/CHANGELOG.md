# AGENTSPACE v2.0.0

Upgrade from v1.10.0. Date: 2026-12-22

## Summary

- Replaces the single-file plan, standalone exp module and base-plan lifecycle with schema-driven v2 plan packages.
- Makes `plan.md` a user-owned contract with a pinned SHA-256; `progress.md` is the agent-maintained execution record.
- Adds fixed content categories, `content_index.md`, allow-listed templates and deterministic package validation.
- Refuses every 1.x → 2.x upgrade before writing; v2 workspaces start with the clean v2 schema.

## Changes

### [Breaking] Unified v2 plan packages

- **What**: each plan is a directory under `plan/todo/NNNN-slug/` or `plan/done/NNNN-slug/` with required `plan.md`, `progress.md`, `content_index.md` and fixed `content/{config,examples,research,reports,runs}/`. `dev-plan` and `exp-plan` share one numeric ID space and lifecycle.
- **Why**: one schema keeps intent, execution state, evidence and content classification separate and machine-validatable.
- **Migration**: not supported. Version 1.x workspaces must not be upgraded; create a new AGENTSPACE v2 workspace.

### [Breaking] Remove standalone exp and base-plan modules

- **What**: removes `exp.md`, `exp/`, exp scripts, `plan/base/`, base-plan scripts and the `agentspace-exp` / `agentspace-base-plan` skills and commands. Experiment goals are `exp-plan` packages.
- **Why**: experiment planning and direction anchors now use the same plan contract and lifecycle as development work.
- **Migration**: not supported. Version 1.x exp and base-plan records are not migrated into v2.

### [Schema] Contract pinning and controlled revisions

- **What**: `start-plan.sh` validates the ready package and pins `plan.md`'s full SHA-256 in `plan/index.md`. After activation, `revise-plan.sh` is the only supported section-scoped writer; it records the user instruction and old/new hashes in `revisions.md`.
- **Why**: the agent must never silently change a plan contract; even a discovered problem is proposed in `progress.md` for the user to decide.
- **Migration**: not supported. v2 starts without legacy contracts.

### [Feature] Fixed templates and deterministic validation

- **What**: adds `templates/plan-schema.json` and templates for dev/exp contracts, progress, content index, design, research, reports and revisions. `scripts/plan-check.py` validates frontmatter, headings, tables, statuses, acceptance traceability, task/round evidence, content registration and completion criteria.
- **Why**: agents fill structured content instead of inventing document shapes; mandatory checks replace prompt-only discipline.
- **Migration**: not supported. Use the v2 templates in a new workspace.

### [Feature] Classified content and local runs

- **What**: `content/` root accepts directories only; fixed categories are `config`, `examples`, `research`, `reports` and local-only `runs`. `content_index.md` records every logical file or bundle, provenance, writer, Git policy and status.
- **Why**: plan evidence stays discoverable and auditable without letting large run output enter git or recreating the retired global examples/tests modules.
- **Migration**: not supported. New v2 packages create the standard directory set automatically.

### [Update] Cross-major refusal

- **What**: update preflight and update-assets detect a target major version greater than the workspace major and stop before any write.
- **Why**: v2 is a clean architecture break; pretending to migrate a 1.x ledger would leave mixed schemas or destroy user state.
- **Migration**: install the v2 plugin and initialize a new v2 workspace. The update flow leaves the 1.x workspace untouched.
