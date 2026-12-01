# AGENTSPACE v0.6.2

Upgrade from v0.6.1. Date: 2026-08-16

## Summary

- Adds the `.codex-plugin/plugin.json` required for Codex ingestion, and includes it in version sync, manifest validation, and regression tests.
- Shared skills, command semantics, workspace assets, and user scripts are identical to v0.6.1; the invocation symbol is handled by the platform and does not enter the skill description or body.

## Changes

### [Addition] Codex standard plugin manifest
- **What**: The repository root gains `.codex-plugin/plugin.json`, declaring `agentspace` v0.6.2, the shared `./skills/`, author, interface metadata, default prompt, and the existing `icons/icon.png` resource. The existing `.zcode-plugin/plugin.json`, `marketplace.json`, and `commands/` are kept as-is.
- **Why**: Codex plugin ingestion requires a standard manifest; this is platform registration-layer compatibility and should not change the trigger semantics of the shared skills or workspace behavior.
- **Migration**: plugin-side. Existing `AGENTSPACE/` workspaces need not create or copy any plugin manifest; the update agent does not modify the user's local marketplace and does not perform a local install.

### [Addition] Dual-manifest version sync and release validation
- **What**: `new-version.sh` syncs the versions of both manifests; `verify-release.sh` validates the Codex manifest's required fields, relative resource paths, and cross-marker version consistency; `tests/t20-plugin-manifest.sh` verifies the manifest contract, that existing commands are preserved, and that the shared skills introduce no platform-name branches.
- **Why**: After a new registration format is added, later versions must not miss the sync, and regression tests pin the boundary of "manifest compatible, shared capabilities not forked".
- **Migration**: workspace-side has no changes to scripts, templates, `.gitignore`, or `AGENTS.md` content; do not perform step 8a content migration or step 8b text operations. Perform only the standard step 8c: run `skills/agentspace-update/scripts/update-version.sh 0.6.2` to update `AGENTSPACE/.agentspace-version.json`, then copy `skills/agentspace-update/versions/v0.6.2/architecture.json` to `AGENTSPACE/.agentspace-architecture.json`; the architecture content is the same as v0.6.1, only the version number changes.
