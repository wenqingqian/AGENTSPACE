# AGENTSPACE v2.5.2

Upgrade from v2.5.1. Date: 2026-12-23

## Summary

- Fix hook command path resolution and exit-code handling so a missing or unresolvable plugin root variable can never turn into a blanket PreToolUse block.

## Changes

### [Fix] Guard lifecycle hook invocation against empty plugin root and python exit code 2
- **What**: In `hooks/hooks.json` (ZCode), `.codex-plugin/plugin.json` (Codex), and `kimi.plugin.json` (Kimi), all nine lifecycle hook `command` strings now invoke the script solely through `${PLUGIN_ROOT}/hooks/agentspace_hook.py`. Each command checks that `${PLUGIN_ROOT}` is non-empty and that the script file exists before calling `python3`; when either check fails it exits 0 (pass). When `python3` runs, only its intentional exit codes 0 (pass) and 2 (block / reminder) are propagated; every other exit code is converted to 0.
- **Why**: Previously `hooks/hooks.json` used `${ZCODE_PLUGIN_ROOT}` and `kimi.plugin.json` used `${KIMI_PLUGIN_ROOT}`; if a host expanded that variable to an empty string, `python3` failed to open `/hooks/agentspace_hook.py` and exited with code 2. Hosts interpret PreToolUse exit code 2 as an explicit tool denial, which blocked all tools (including read-only commands) and caused an infinite retry loop. Standardizing on `${PLUGIN_ROOT}` removes host-specific variable mismatch, and the file-existence plus exit-code guard ensures interpreter/loader failures fail open.
- **Migration**: Handled by plugin reinstall/update on each host: replace the plugin's `hooks/hooks.json`, `.codex-plugin/plugin.json`, and `kimi.plugin.json` from the v2.5.2 package, then reload the plugin (restart the session or Codex app-server / Kimi session) so hosts load the updated hook commands. No workspace ledger files, scripts, or `AGENTS.md` content change; `versions/v2.5.2/architecture.json` is unchanged from v2.5.1 apart from `version`. Users on hosts that do not export `PLUGIN_ROOT` to plugin hook subprocesses will see hooks fail open (exit 0) rather than block tools.
