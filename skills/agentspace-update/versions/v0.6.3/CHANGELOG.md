# AGENTSPACE v0.6.3

Upgrade from v0.6.2. Date: 2026-08-19

## Summary

- Adds the `kimi.plugin.json` required for Kimi Code ingestion, included in three-manifest version sync, manifest validation, and regression tests.
- Shared skills, command semantics, workspace assets, and user scripts are identical to v0.6.2; the invocation symbol is handled by the platform and does not enter the skill description or body. Kimi's official documentation does not publish a marketplace listing process; installation goes through the local `/plugins install` (a zip/GitHub URL also works), so there is no corresponding marketplace manifest file.

## Changes

### [Addition] Kimi standard plugin manifest
- **What**: The repository root gains `kimi.plugin.json`, declaring `agentspace` v0.6.3, the shared `./skills/`, author, homepage, license, keywords, and interface metadata (displayName / shortDescription / longDescription / developerName / websiteURL). The existing `.zcode-plugin/plugin.json`, `.codex-plugin/plugin.json`, `marketplace.json`, and `commands/` are kept as-is.
- **Why**: Kimi Code plugin ingestion requires a manifest (`<plugin_root>/kimi.plugin.json`, where `name` is the only required field and must match `[a-z0-9][a-z0-9_-]{0,63}`); this is platform registration-layer compatibility and should not change the trigger semantics of the shared skills or workspace behavior.
- **Migration**: plugin-side. Existing `AGENTSPACE/` workspaces need not create or copy any plugin manifest; the update agent does not modify the user's local marketplace and does not perform a local install.

### [Addition] Three-manifest version sync and release validation
- **What**: `new-version.sh` syncs the versions of all three manifests (zcode / codex / kimi); `verify-release.sh` validates the Kimi manifest contract (name regex, skills path, interface required metadata) and cross-marker version consistency; `tests/t20-plugin-manifest.sh` verifies the three-manifest contract, that existing commands are preserved, and that the shared skills introduce no platform-name branches.
- **Why**: After a new registration format is added, later versions must not miss the sync, and regression tests pin the boundary of "manifest compatible, shared capabilities not forked".
- **Migration**: workspace-side has no changes to scripts, templates, `.gitignore`, or `AGENTS.md` content; do not perform step 8a content migration or step 8b text operations. Perform only the standard step 8c: run `skills/agentspace-update/scripts/update-version.sh 0.6.3` to update `AGENTSPACE/.agentspace-version.json`, then copy `skills/agentspace-update/versions/v0.6.3/architecture.json` to `AGENTSPACE/.agentspace-architecture.json`; the architecture content is the same as v0.6.2, only the version number changes.
