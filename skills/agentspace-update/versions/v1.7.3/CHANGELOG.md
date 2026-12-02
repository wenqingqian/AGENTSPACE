# AGENTSPACE v1.7.3

Upgrade from v1.7.2. Date: 2026-11-25

## Summary

- Taxonomy redrawn: examples and tests are no longer built in (reusable configuration and test scripts belong in the code repositories, and the experiment environment gets its own `env.md`); data and utils become on-demand modules (created only on first use, removable when empty); registered-experiment specs move from `examples/exp_spec/` to `exp/exp_spec/`
- The migration is traceable end to end: reference census → path mapping table → mechanical rewrites (two new verbs, `seed` and `retire-module`) + a few agent judgements → post-update verification of "zero new broken links + zero references to retired paths"; base plans in `plan/base/` are never rewritten, and the mapping table is the permanent explanation
- Old modules that hold content are not deleted: empty `examples`, `tests`, `data` and `utils` are removed; ones with content are kept as-is and automatically registered as workspace modules (`register.md`), so no file is lost
- The AGENTS.md module section becomes a "where things go" decision table (ordinary runs follow the iteration; exp holds only important experiments the user designates; top-level data/ is input while data/ and exp_data/ inside a unit are outputs; configuration and test scripts belong with the code); the iteration readme template gains a run-log table and the `data/runs/r<N>/` convention
- doctor gains report-only organisation hints ([hint], not affecting the exit code); release gates and the rehearsal follow the migration protocol; new dedicated t47 regression

## Changes

### [Breaking] Taxonomy redrawn: env.md replaces tests.md, exp_spec moves, data and utils become on-demand
- **What**: The asset tree drops `examples.md`, `tests.md`, `data.md` and `utils.md` and gains `env.md` (the single source of truth for the experiment environment) and `templates/entry-{data,utils}.md` (seeds for the on-demand modules); the registered-experiment spec directory moves from `examples/exp_spec/exp_NNNN/` to `exp/exp_spec/exp_NNNN/` (new-exp / complete-exp / reopen-exp / doctor [16] change paths in sync); new `scripts/optional-module.sh enable|disable <data|utils>`; `register-module.sh` gains `--adopt <name>`; init no longer creates the data/utils/examples/tests directories and entry files; the architecture snapshot's `modules` lists only the permanent modules (plan / iterations / exp / env / notes / register / handoff) and gains `optionalModules` (data / utils); the update script gains two verbs, `seed` (seed a content entry file from the asset) and `retire-module` (remove when empty, keep and register when it holds content), and `rewrite-path` explicitly answers `nothing` when no file matches.
- **Why**: Three premises from the user — exp is an entry the user designates specifically for managing important experiments, and not every experiment becomes an exp; `data` (datasets needed for a run, etc.) is a different thing from experiment outputs; examples and tests often go unused, and even when used they lack organisation and have blurred boundaries. Under two criteria — "is the lifecycle bound to one work unit or shared across units" and "is it the definition of how to run or the record of what was run": configuration and test scripts share the code's lifecycle and belong in the code repositories; the experiment environment is a project fact and gets its own document; data has a clear responsibility (run inputs) but not every project needs it, hence on-demand.
- **Migration**:
  1. (handled by step 8a) `scripts/`, `templates/` and `.gitignore` are replaced wholesale: new `optional-module.sh`, `templates/entry-{data,utils}.md` and the run-log section; the paths and file lists in `doctor.sh`/`status.sh` change in sync.
  2. **AGENTS.md**: done by the sync instruction (preview with `--dry-run` first, then execute once for real; the baselines are the two assets in the v1.7.2 archive):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.2/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.2/agents-md-light.md"
```

     The sync replaces the whole module section with the decision table and four subsections; user-owned and custom sections are unchanged (lines the workspace wrote are preserved verbatim). **Residue of the old module section**: if the workspace added lines under the retired subsections `### data` / `### examples` / `### utils` / `### tests`, the sync reduces those subsections to an orphan block of "heading + `<!-- workspace additions kept by the update -->` + added lines". Handle each one: move the added lines to their new home (`data.md` / `utils.md` / `notes/`), then delete the orphan block's heading and marker; the update report lists every such block (the `managed_drift` lines name the lines in them). If an orphan block has no added lines, the sync has already discarded it, so nothing needs doing.
  3. **env.md**: seed it first, then move the environment facts over from `tests.md`:

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" seed env.md
```

     If `env.md` already exists, this step is a no-op (`already env.md`). Then perform one text move yourself: append the filled-in rows (excluding placeholder comment rows) of the `AGENTSPACE/tests.md` `## 实验环境` table to `AGENTSPACE/env.md`'s environment table, and delete the corresponding rows from `tests.md`. The seeded `env.md` uses the target schema (`## Experiment environment`, `| Item | Value |`), not the old Chinese heading — map the five values by row label. If `env.md` already contains the same rows, it is already applied (no-op). The rows of the `tests.md` `## 测试脚本` table belong to the code repositories (test scripts are versioned with the code): list those script paths in the report and let the user decide which repository to move them into.
  4. **exp_spec relocation** (mechanical, idempotent):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" relocate examples/exp_spec exp/exp_spec
```

     Then run the step 2 sync, **and only then** rewrite references (the order must not be reversed — rewriting first turns the old managed lines in AGENTS.md into "workspace added lines", letting them survive the sync inside the file):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" rewrite-path examples/exp_spec exp/exp_spec
```

     `relocate` refuses when both sides exist (merge by hand first) and answers `nothing` when the source does not exist; `rewrite-path` changes path references in workspace documents to the new path (`scripts/` and `plan/base/` are not touched; the latter cannot be rewritten). Ignored files are outside the scan.
  5. **Retire the four old modules** (mechanical, idempotent; run in order):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module tests
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module examples
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module data
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module utils
```

     Each module has three possible outcomes: `retired <name>` (empty module, entry file and directory deleted) · `kept <name> (holds content …)` (has content: kept as-is and automatically registered as a workspace module by appending a line to `register.md`) · `already gone` / `kept … already registered` (already handled). **`kept` is an expected outcome, not a failure**: it means this workspace really uses the module; record `applied (kept)` in the migration ledger. For `examples`, run step 4 first, otherwise `examples/exp_spec/` makes it count as holding content.
  6. **Documents outside AGENTS.md that reference retired paths** (performed by you): decide each one against the mapping table below — if what is referenced moved, change it to the new path (step 4 has already mechanically rewritten the `examples/exp_spec` path references); if the referenced module was kept, leave it unchanged; if the referenced module was removed, delete the reference or reword it descriptively. **Base plans in `plan/base/` are never rewritten** — they are immutable history, and the mapping table is the permanent explanation. Old path references outside `plan/base/` are rewritten mechanically by step 4 (plan documents, iteration readmes and notes are rewritten too, keeping references reachable; the mapping table is the permanent cross-reference); this step handles only the remaining module-level references in the mapping table: modules that were kept stay unchanged, and removed modules are deleted or reworded descriptively without writing the old path.
  7. **Ledger path mapping table** (a permanent record, for cross-reference when reading historical documents):

     | Old path | New location |
     | --- | --- |
     | `examples/exp_spec/exp_NNNN/` | `exp/exp_spec/exp_NNNN/` |
     | `tests.md`'s `## 实验环境` table | `env.md`'s `## Experiment environment` table |
     | `tests.md`'s `## 测试脚本` table / `tests/` | Code repositories (test scripts are versioned with the code) |
     | `examples.md` + `examples/` | Code repositories (reusable configuration is versioned with the code) |
     | `data.md` + `data/` | Kept (on-demand module; removed when empty) |
     | `utils.md` + `utils/` | Kept (on-demand module; removed when empty) |

  8. **Verification**: the 6.7 command carries one `--synced` per baseline (two in total) and the retired-paths line below (keep only the ones this workspace actually retired — e.g. when `examples` was kept, do not pass `--retired examples.md`):

     Retired paths: `examples/exp_spec` `tests.md` `tests/` `examples.md` `examples/`

     Expect `retired_refs: 0` and `new_broken_links: 0`; if anything remains, handle it per the 6.7 guidance and run again.
  9. Plugin side (skill text, README, templates, architecture snapshot) ships with the plugin; no workspace action required.

### [Addition] Decision table, run log and organisation hints
- **What**: The module section of AGENTS.md becomes a "where things go" decision table (11 rows: task / code change / registered experiment / run / environment / lessons / shared inputs / ledger-aware tools / configuration and test scripts / workspace modules / session handoff) plus four subsections ("plan and iterations", "exp", "env, data and utils", "notes, register and handoff"), and the resident size stays within the 12 KB budget; `templates/iteration-readme.md` gains a "Run log" table between "Environment" and "Result" (round / parameters and configuration / result / run directory), with the convention of one `data/runs/r<N>/` directory per run holding inputs and outputs together; doctor gains `[18] organization hints`: hints for loose files at the top level of `data/` and `utils/` and for "files scattered around with no runs/ directory", all `[hint]` lines, **never counted as issues, never changing the exit code**, and a wrap-up stays green as usual.
- **Why**: With many modules, "where exactly does this content go" was scattered across ten paragraphs of description, and the decision table puts the criteria in one place; a run (one set of parameters → one set of results) previously could only be recorded as free-form prose, making reports and reproduction hard to find.
- **Migration**: AGENTS.md and the templates are updated by this version's sync instruction / step 8a; doctor is replaced by 8a. Existing iteration readmes are not retroactively changed (their run records stay as free-form prose); newly opened iterations get the new table from the template.

### [Fix] Migration tooling and tests
- **What**: `update-assets.sh` gains `seed <rel>` (seed a content entry file from the asset; a no-op if it already exists) and `retire-module <name>` (remove when empty, keep and register as a workspace module in `register.md` when it holds content; result lines `retired` / `kept` / `already`); the commit manifest of these two and of `relocate` lists only the **tracked files** that were moved or deleted (directories are no longer manifest paths — a moved directory no longer exists, and `git add` would reject the whole list), a module's "has content" test uses the new helper `as_content_rows` (header rows, separator rows and template rows holding only a label plus a placeholder comment do not count as content), and the directory side uses `as_module_paths` and judges by "entries" (symlinks, empty run directories and subtrees holding only `.gitkeep` all count as content; a failed judgement refuses, and never `rm -rf`); when `retire-module` removes an empty module it also deletes its `register.md` row and refreshes the plugin's own `示例:` guidance line (old rows inherited by the workspace no longer reference removed modules), and `optional-module.sh disable` likewise clears the `register.md` row it registered; `seed` accepts only top-level entry files and rejects `AGENTS.md` (which `sync-agents-md` syncs against baselines); `relocate` also writes untracked but non-ignored target files into the manifest (only tracked files in the source directory are recorded as deletions); `rewrite-path` explicitly answers `nothing` when nothing matches; the rehearsal tooling accepts these result lines and executes them as mechanical verbs; verify-release's light-asset contract, status's self-maintained table list and expand-light's module list follow the taxonomy change; the example references in `register.md` and the templates to `tests.md` / `examples/` are updated in sync; new t47 (reference-integrity migration: a workspace with historical documents, registered experiments and all four old modules runs the full migration, verifying zero new broken links and zero retired references, no file lost from kept modules, zero rewriting of base plans, and a re-runnable migration) and t48 (module-content judgement and ledger shapes: the row-count matrix, symlink/empty-run-directory/`.gitkeep` subtree retention, the doctor contract for a one-half module, `as_insert_row` shapes for CRLF/trailing whitespace/missing sections, `relocate` manifest listing files only, `retire-module --dry-run` writing nothing to disk, `register.md` row cleanup on disable and retire, `示例:` row refresh, and the `seed` guard), with existing tests re-pinned to the new paths and file lists.
- **Why**: If the migration relied on the agent editing by hand, the rehearsal could not prove it executable; retired paths and broken links are the most real risk of this large deletion. The migration order is also constrained: reference rewriting must come after the AGENTS.md sync — rewriting the paths in the old managed lines first makes them no longer match the baseline, so they would be treated as workspace added lines and survive the sync inside the file (this version's t47 and the rehearsal both cover this order).
- **Migration**: Development tools and tests; no workspace action required.
