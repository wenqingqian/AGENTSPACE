# AGENTSPACE v2.1.0

Upgrade from v2.0.1. Date: 2026-12-22

## Summary

- Add plugin-declared lifecycle hooks across the three plugin formats without touching user-global hook configuration files: PreToolUse protects script-maintained workspace view files and pinned plan contracts and blocks ungated `git commit` in registered code repositories; SessionStart injects a compact run card of active plans, current step, next task, git branch/commit and ledger dirty flag.
- Add no-hooks opt-out switches: `--no-hooks` on both initialization scripts, a per-workspace `.agentspace-hooks-off` marker file under `AGENTSPACE/`, and the `AGENTSPACE_NO_HOOKS=1` environment variable.
- Validate plugin hook declarations in release verification (`hooks/hooks.json` for ZCode, manifest `hooks` maps/arrays for Codex and Kimi) and cover the declared commands with subprocess-level contract tests. Workspace files under `AGENTSPACE/` are unchanged in shape or content (only the standard step 8c version marker update).

## Changes

### [Addition] Lifecycle hook runtime and plugin declarations

- **What**: Adds plugin-root `hooks/agentspace_hook.py` (Python standard library only) and `hooks/hooks.json`, plus `hooks` declarations in `kimi.plugin.json` and `.codex-plugin/plugin.json`. `PreToolUse` exits 2 with a stderr reason (empty stdout) when Write/Edit targets `AGENTSPACE/plan.md`, `plan/index.md`, `iterations.md`, `iterations/index.md`, `notes.md`, `register.md`, or a package `plan.md` under `plan/done/` or with `progress.md` status other than `todo`, and for narrow `git commit` invocations in `.agentspace-repos` entries that omit `commit-check.sh`. Draft `plan.md` (`status: todo`), `progress.md`, ledger commits and unregistered repositories pass. `SessionStart` (matcher `startup|resume`) prints `{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": ...}}` with a run card of at most 1200 characters. Hook runtime errors and ambiguous shell parsing allow the action.
- **Why**: Rules written only in Markdown rely on the agent remembering them on every turn; plugin hooks enforce the narrowest invariants at tool time and keep session re-orientation to a small run card instead of re-reading long rule files. Plugin declarations avoid modifying `~/.kimi-code/config.toml` or other global host hook files.
- **Migration**: plugin-side only; no file under `AGENTSPACE/` is created, deleted or rewritten by this change, and no `AGENTS.md` sync or text operation is needed. Step 8a (`update-assets.sh replace`) finds managed workspace assets unchanged. The user must ensure the plugin installation itself is updated/reloaded (Codex also requires the user to review and approve the plugin hook hashes before Codex runs untrusted plugin hooks). Never edit `~/.kimi-code/config.toml` or host user config files during the workspace update.

### [Addition] No-hooks opt-out switches on init scripts and hook runtime

- **What**: `skills/agentspace-init/scripts/init-agentspace.sh` and `skills/agentspace-init-light/scripts/init-agentspace-light.sh` accept `--no-hooks` and create `AGENTSPACE/.agentspace-hooks-off` before the initial ledger commit. `hooks/agentspace_hook.py` checks `AGENTSPACE_NO_HOOKS` (1/true/yes/on) and `<workspace>/AGENTSPACE/.agentspace-hooks-off` first and exits 0 with no output when either is present. READMEs document hook behavior, Codex hook-hash trust and these opt-outs.
- **Why**: users need a deterministic, reversible way to run a workspace without hooks (`--no-hooks` fallback) per workspace or via environment.
- **Migration**: plugin-side only for the scripts and docs. Existing v2.0.1 workspaces keep working with hooks enabled by default once the updated plugin is reloaded; to run an existing workspace without hooks, create an empty `AGENTSPACE/.agentspace-hooks-off` file in that ledger (commit it inside the ledger git repository if desired so `doctor` sees a clean tree; no script edits or migrations are required). Do not run `--no-hooks` init on an existing `AGENTSPACE/` directory — init is idempotent and never re-initializes.

### [Tests] Release-gate hook schema checks and subprocess contract tests

- **What**: `verify-release.sh` checks `hooks/hooks.json` and Codex manifest `hooks` structure (supported events, matcher/hooks groups, `type: command` entries, allowed keys, valid regex matchers, timeouts) and validates `hooks/hooks.json` JSON syntax. `tests/t63-lifecycle-hooks.sh` substitutes plugin-root variables in every declared command and executes it via `subprocess` for allow/deny payloads, strict stdout JSON checks, opt-out switches and real `--no-hooks` init runs.
- **Why**: prevents silent schema mismatches (Kimi array vs ZCode/Codex event maps) and verifies real process exit codes and output contracts rather than static JSON shape alone.
- **Migration**: plugin development tooling only; nothing under `AGENTSPACE/` changes from this block. The standard step 8c updates `AGENTSPACE/.agentspace-version.json` and `AGENTSPACE/.agentspace-architecture.json` to version 2.1.0 as part of the update transaction.
