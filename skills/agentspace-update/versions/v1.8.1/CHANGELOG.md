# AGENTSPACE v1.8.1

Upgrade from v1.8.0. Date: 2026-12-02

## Summary

- Lifecycle-lab fix pack: the documented 1.6.1 → 1.8.1 chain now succeeds on a full workspace with kept modules, index links render from the index file, and `update-verify --current` can audit the post-update state.
- The correction rule gains a legal script path (`revise-iteration`) and three explicit tiers; doctor reports content links, data artifacts, plan lifecycle and note Status/Current/index consistency as hints.
- Notes gain `Status` / `Supersedes` / `Current` plus `notes-migrate` and `refresh-note-index`; plan and Run-log schema targets match the templates; the light edition guard cannot be bypassed by a hand-created directory.
- Status output, experiment-report language, root-AGENTS/handoff reporting and the historical migration instructions are corrected.

## Changes

### [Fix] Correction rule: legal script path and three tiers

- **What**: the workspace AGENTS.md (full and light) and the daily skill spell out three tiers: (1) an active `plan/base/` file is never edited — report it; (2) factual/bookkeeping statements — plan Related/checkboxes, content documents, script-maintained Summary/Result cells — are corrected with evidence; a Summary/Result cell is changed only through the new `scripts/revise-iteration.sh <id> --summary … --result … --evidence … [--dry-run]`, which updates `iterations.md`/`iterations/index.md` and appends the correction line to the readme Log; (3) plan goals/direction/acceptance and user-authored rules need the user's confirmation. Doctor reports a readme-H1 vs index-Summary mismatch as a hint only.
- **Why**: the 1.8 rule required correcting a falsified record in the same session, but the index tables were scripts-only and no script could retitle or amend a closed iteration; agents could only report, so known-false entry rows stayed in the always-read view. The guard also used one undefined phrase for two different scopes.
- **Migration**:
  1. The AGENTS.md sync replaces the managed rules (one sync line for this version):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.8.0/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.8.0/agents-md-light.md" --dry-run
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.8.0/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.8.0/agents-md-light.md"
```

  2. Step 8a installs `revise-iteration.sh`. A stale Summary/Result the update report finds is corrected with it and its evidence; never hand-edit the index tables.

### [Fix] The documented update chain works with the legacy registry heading

- **What**: `retire-module`, `register-module` and `optional-module disable` resolve the registry section that is actually present — `## Registered modules` or the pre-v1.7.4 `## 已注册模块`. `as_module_registered` accepts the resolved section, and doctor [12] reads the same heading and warns when both headings exist.
- **Why**: the lifecycle lab ran the chain in documented version order on a 1.6.1 full workspace with a kept `tests`/`data`/`utils` module; v1.7.3 `retire-module` ran before v1.7.4 `rename-schema` and died on the missing English section. The only working order was documented in a test, not in the changelog.
- **Migration**: handled by step 8a (scripts/templates/.gitignore are replaced). No manual action; the existing `rename-schema` step later renames the heading.

### [Fix] Index links are relative to the index file; plan rows stay in the main table

- **What**: `new-plan`, `new-iteration`, `new-exp`, `complete-plan`, `start-exp`, `complete-exp`, `reopen-exp` and `new-base-plan` emit Link cells relative to the index file that carries them (`plan/index.md` → `todo/...`, `iterations/index.md` → `iteration_NNNN/readme.md`, `exp/index.md` → `todo/...`). `new-plan` inserts its row into the main Plans table, after the last numeric plan row, instead of appending at EOF under `## Base plans`. Two idempotent workspace scripts migrate existing workspaces: `fix-index-links.sh` and `fix-plan-index.sh`; the update-assets verb `normalize-index` runs both inside the transaction lock. Doctor [4] resolves index links from the index file's directory and reports legacy root-relative links as hints; `update-verify` reports current and pre-existing broken-link counts.
- **Why**: root-relative targets in a subdirectory index render as `plan/plan/...` and `iterations/iterations/...`, while doctor resolved them from the workspace root and stayed green; a new plan row under the Base table rendered with the wrong columns.
- **Migration**:
  1. Step 8a installs the new scripts.
  2. Run the migration (idempotent; the dry-run prints the planned changes and the real run adds the changed paths to the commit manifest):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" normalize-index --dry-run
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" normalize-index
```

  3. The normal verification below sees the post-migration state. Do not hand-edit the index tables; `normalize-index` is the only writer for this repair.

### [Fix] Post-update verification has a current-state mode

- **What**: `update-verify.sh` gains `--current`: it still checks managed files, the architecture snapshot, links, sync baselines and retired tokens, but skips the user-owned AGENTS.md section invariant and adds `current_broken_links` / `pre_existing_broken_links`. The update-time verification keeps the full user-section invariant.
- **Why**: a session that follows the 1.8 correction rule may legitimately correct its own prose after the update; re-running the recorded command then reported `agents_md_user_sections: differ`, and post-update iteration rows made the recorded command fail even though `GATE` was green. The distinction between the transaction-time check and a later current-state check is now explicit.
- **Migration**: no workspace change. After an update, use the normal command below; a later audit may append `--current` to the same command.

### [Fix] Doctor checks reach the current-state content

- **What**: doctor [4] also scans tracked content documents outside the script-managed tables (relative to each document), [18] checks a `corrected:` or `> correction:` line in `notes.md`, `env.md`, `tests.md`, `benchmarks.md` and exp manuals and accepts `evidence:` or `证据：`, [19] checks iteration Data-artifact paths and note Data lines, [20] hints at all-checked-but-todo plans, and [21] checks note Status/Current/tags and notes.md Takeaway consistency. `scripts/doctor-content.py` implements the content scanners; all findings are report-only hints and never change the exit code. The doctor skill adds `env.md` to Phase B and documents the hint checks.
- **Why**: the lab lost an iteration's only raw comparison file while doctor stayed green, found iteration→note links only with a custom checker, and left empty environment tables and stale `tests.md` pointers in place. Green must not imply more than the tool measured.
- **Migration**: handled by step 8a; no data change. The hints name the fix (`notes-migrate`, `refresh-note-index`, `revise-iteration`, or a user decision for user-owned content).

### [Fix] Notes lifecycle: Status, Supersedes, Current and an index refresh

- **What**: `templates/note.md` gains `> Status: active|superseded|retired`, optional `> Supersedes:`, and `> Current:` (the one-line retrieval conclusion). `notes-migrate.sh` adds the missing fields to legacy notes (Current is copied from Conclusion), `refresh-note-index.sh` rebuilds the notes.md Takeaway from Current, and both are idempotent and support `--dry-run`. Notes.md's write rule includes `exp_NNNN` and the lowercase ASCII tag convention. Doctor [21] reports missing fields, a superseded note without Supersedes, non-conforming tags and a stale Takeaway as hints.
- **Why**: corrections were appended as footnotes while the body and the retrieval index kept the old present-tense claim; note bodies and the index drifted apart, and tags had no controlled spelling. The index is the cold-start retrieval surface, so the current conclusion must be the line it shows.
- **Migration**:
  1. Step 8a installs the template and scripts.
  2. Run the field migration and index refresh (idempotent; dry-run first):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" notes-migrate --dry-run
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" notes-migrate
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" refresh-note-index --dry-run
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" refresh-note-index
```

  3. A note whose body still states the superseded implementation is corrected in place under the three-tier rule; `Current` and the index follow. A note that replaces another sets `Status: superseded` and `Supersedes:`; nothing merges automatically.

### [Fix] Plan lifecycle, symbol references, and the tracked exp report summary

- **What**: `templates/plan.md` tells agents to reference code by symbol (`path.py::symbol`), record a negative result instead of bundling, and close the plan with `complete-plan` once every box is checked; doctor [20] hints at the all-checked-but-todo shape. `templates/iteration-readme.md` and `templates/exp-manual.md` state the correction-line exception to their append-only rule; the exp manual gains a tracked `## Report summary` section. `agentspace-better-exp-report` (EN and zh) follows the workspace language and names the exp manual's Report summary/Result as the tracked deliverable; the full report stays local under `exp_data`.
- **Why**: the lab left completed plans in todo (so plan-level knowledge was never distilled), rotted line-number anchors, and left experiment reports only in gitignored `exp_data`. A tracked summary is what survives git, audit and migration.
- **Migration**: step 8a replaces the templates; the two skills ship with the plugin. No data rewrite; existing plan line numbers are converted when the plan is next touched, and a complete-plan close remains user-driven.

### [Fix] Schema targets and documentation drift

- **What**: `rename-schema` maps the old data header to `| Dataset | Description | Source | Link |` and the old Run log header to `| Round | Params / config | Result | Run dir |`, and gains old → new rows for workspaces that already ran the previous target (`Name`, `Parameters / configs`). The update skill no longer says templates stay Chinese; status.sh no longer prints an empty `plugin v` field; `README` shows the status command shape; the light edition guard refuses a hand-created module directory unless the official `expand-light` full module set is present and names the update path; the update skill reports a pending handoff and a root `AGENTS.md` that still points to `tests.md` as user-owned follow-ups; the v1.7.2/v1.7.3/v1.7.4 historical instructions are corrected where they described a different actual behavior.
- **Why**: the lab found two schemas for data/Run log, an English-only workspace whose report skill mandated Chinese, a stale `tests.md` pointer in host AGENTS.md, an empty plugin version in status, and a light workspace that bypassed its guard by creating one directory.
- **Migration**:
  1. Step 8a installs the scripts/templates; run `rename-schema` (idempotent) so a v1.8.0 `Name` / `Parameters / configs` header reaches the current target:

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" rename-schema
```

  2. Doctor [18] may report an empty `tests.md` environment table and a stale root-AGENTS pointer. Both are user-owned/report-only: delete the emptied table or update the root file only with the user's confirmation; env.md is the source of truth.
  3. A pending handoff that describes the pre-update edition is reported; consume or refresh it rather than letting it steer the next session.

### [Tests]

- New t50 (legacy registry heading, documented order), t51 (`revise-iteration` cells, correction line, idempotence/dry-run), t52 (index-link and plan-row migration), t53 (light edition guard), t54 (notes lifecycle and doctor hints), t55 (migration verbs inside the update transaction). t39/t40/t43/t45/t47/t49 are updated for the new link format, guard, doctor hints and latest archive. The release gate adds the new scripts and the `SEC_REGISTERED_LEGACY` constant to the architecture contracts; the v1.8.1 archive, README history and rehearsal are part of this release.
