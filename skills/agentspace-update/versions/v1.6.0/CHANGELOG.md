# AGENTSPACE v1.6.0

Upgrade from v1.5.3. Date: 2026-09-13

## Summary

- New `/agentspace-init-light`: a lightweight workspace that creates only the plan module (plan.md + plan/ including the base-plan lifecycle); the full scripts/templates are deployed as usual
- The light workspace describes itself: AGENTS.md carries a `## agentspace edition: light` block, and architecture.json is a subset snapshot with modules=["plan"]
- Transition scripts for uninitialized modules are uniformly rejected through lib.sh's `as_require_module` with an extension path in the message; complete-plan adapts its closing hint when there is no notes module
- The update flow gains light-workspace detection and an extension contract (extend to the full form first, then run the changelog chain)

## Changes

### [Addition] agentspace-init-light skill and /agentspace-init-light command
- **What**: New 14th skill `agentspace-init-light` (SKILL.md + SKILL.zh-CN.md + scripts/init-agentspace-light.sh + assets/) and the slash command `commands/agentspace-init-light.md`. Light initialization creates only the plan module: AGENTSPACE/AGENTS.md (light version, with the edition marker), plan.md, plan/{index.md,todo,done,base}, .gitignore, .agentspace-version.json, .agentspace-architecture.json (light subset snapshot), .agentspace-repos, .agentspace-whitelist, and the full scripts/ and templates/ (copied from the same source as /agentspace-init); the root AGENTS.md is created from the light template.
- **Why**: Projects that only need task-plan management do not have to carry the other 9 modules.
- **Migration**: Purely plugin-side addition; no action is needed in the workspace.

### [Addition] Light-workspace script guard and complete-plan adaptation
- **What**: lib.sh gains `as_require_module <入口路径> <模块名>` (the contract is that the entry path's existence means the module is initialized; handoff uses a directory as its entry — the script rebuilds index.md when it is absent, so only an absent directory means uninitialized); new-iteration.sh / close-iteration.sh (guarding iterations.md), new-exp.sh / start-exp.sh / complete-exp.sh (guarding exp.md), register-module.sh (guarding register.md), and handoff.sh (guarding the handoff/ directory) call this guard after argument validation and before any read or write — a light workspace is rejected with a prompt to run /agentspace-update. complete-plan.sh branches its closing hint: when notes.md is present (full workspace) it outputs the same MUST line and commit hint as before, verbatim; when absent (light) it outputs the light-adapted line and the commit hint excludes the notes path. doctor [7] silently skips a missing notes.md; status.sh's most-recently-closed anchor read tolerates a missing iterations/index.md. init-agentspace.sh itself has no behavior change.
- **Why**: Under a light workspace the module scripts previously died in awk with "section not found"; under a full workspace the guard always passes and behavior is unchanged.
- **Migration**: scripts are replaced wholesale from the assets by update-flow step 8a; the agent need not act manually. The workspace AGENTS.md / table structures / .gitignore are unchanged (a pure 8a + 8c release).

### [Addition] Light-workspace detection and extension contract (update flow)
- **What**: The agentspace-update skill (SKILL.md step 6c2 / SKILL.zh-CN.md) gains light detection and extension rules — detection: AGENTS.md carries a `## agentspace edition` block (value `light`), or the workspace architecture.json's modules are a proper subset of the same-version archive's modules; extension (before applying the changelog chain): copy the missing module files from the canonical asset `skills/agentspace-init/assets/agentspace/` (iterations.md + iterations/, exp.md + exp/, data.md + data/, examples.md + examples/, utils.md + utils/, tests.md + tests/, notes.md + notes/, register.md, handoff/index.md), merge AGENTS.md intelligently into the full form per the canonical asset and delete the edition block (the project introduction/root repository introduction/user rules are preserved verbatim), and record `applied — light expansion` in the migration ledger; changelog entries for already-extended modules are verified against the target architecture.json and then recorded as `not-applicable` instead of being replayed blindly; if the user rejects an entry belonging to a missing module, that module stays missing.
- **Why**: Light is a starting point, not a permanent form; the update chain's diff and migration need a deterministic extension contract.
- **Migration**: Purely plugin-side rule addition; this update (workspace v1.5.3) does not involve it — the contract serves future updates of light workspaces.

### [Addition] Release tooling and gate synchronization
- **What**: new-version.sh's version-marker surface goes from 7 to 8 (adding the init-light asset architecture.json); verify-release [1] version consistency includes the same marker; new [15] light-asset contract check (light architecture file set == latest full archive − uninitialized module files, modules==["plan"], version/constants consistent with the full archive, light AGENTS.md carries the edition marker, [8] gains the light extension mechanism pair). tests gains t39 (light-workspace full-contract regression). All are repository-root development tools/tests and do not enter deployed workspaces.
- **Why**: Light assets are derived snapshots; without a gate they would drift silently as the full architecture evolves.
- **Migration**: Development tools and tests; no action is needed in the workspace.
