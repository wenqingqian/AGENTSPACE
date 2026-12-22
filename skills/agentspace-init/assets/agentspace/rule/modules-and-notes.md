# Module, notes and handoff rules

## env, data and utils

- `env.md` is the single source of truth for how the project runs. Update it the same day environment facts change (machine, conda/container, Python path, dependencies) and commit by path.
- `data` (shared inputs) and `utils` (ledger-reading tools) are on-demand modules in full workspaces, enabled or disabled only with user confirmation:
  - `AGENTSPACE/scripts/optional-module.sh enable data|utils` creates `<name>.md` and `<name>/` (refuses if already present).
  - Register entries in `data.md` / `utils.md` per its table columns and group files by topic under `<name>/<topic>/`.
  - `AGENTSPACE/scripts/optional-module.sh disable data|utils` refuses while table data rows or non-`.gitkeep` files exist.
  - Shared outputs reused across plans are registered in `data.md`; ordinary run output stays in the plan package `content/runs/`.

## notes

- Distill transferable lessons from `templates/note.md` when a plan completes or a durable pitfall appears. Required fields: `> Source:` naming an existing `plan:NNNN` or `iteration_NNNN`; `> Tags:` lowercase ASCII slash-separated (comma-separated list allowed); `> Current:` one-line conclusion. For an `iteration_NNNN` source, link the iteration readme in `## Details` (doctor [8]).
- **Admission model**: a note's `Status` in the file is its declared state; default views (`notes.md` and `as.py recall`) admit a note only when its **effective status** is `active`:
  - `Status: active` AND valid `Last verified: YYYY-MM-DD`, AND `Scope` (if set) has no host commits since `Verified commit` and no missing Scope paths, AND no other active note shares its `Topic` key, AND no supersession cycle. Otherwise effective status becomes `unverified`, `stale` or `contested` and the note leaves `notes.md` and default `recall` immediately (computed live, no manual flag to forget).
  - `Status: superseded` or `retracted` notes are archived audit history: never admitted by default, never applied. Their files stay in `notes/` with a `do not apply` banner; they are never hard-deleted by scripts.
- **Lifecycle commands (scripts only — never hand-edit `notes.md`)**:
  - `python3 AGENTSPACE/scripts/as.py new-note "<title>" --source plan:NNNN --current "<one line>" [--topic key] [--scope src/a.py,docs/x] [--tags tag/a] [--status active|unverified] [--supersedes notes/old.md]`: creates from template and rebuilds `notes.md` (`active` stamps `Last verified` and host `Verified commit`; `--topic` collision with another active note requires `--supersedes`).
  - `python3 AGENTSPACE/scripts/as.py verify-note <note> [--current ...] [--topic ...] [--scope ...] [--supersedes ...]`: run **after checking current code, tests and commits**. Sets `Status: active`, `Last verified` and `Verified commit`, updates fields, rebuilds index. If an older active note holds the same `Topic`, pass `--supersedes notes/<old>.md` so the old note becomes `superseded` in the same transaction.
  - `python3 AGENTSPACE/scripts/as.py supersede-note <old> --by <new>`: replaces old with new (`Superseded by` on old, `Supersedes` on new, banner on old, row removed from `notes.md`). Refuses self-links and cycles.
  - `python3 AGENTSPACE/scripts/as.py retract-note <note> --reason "<evidence-based reason>"`: withdraws a wrong note (`Status: retracted`, banner and reason recorded); kept on disk for audit.
  - `python3 AGENTSPACE/scripts/as.py recall "<query>" [--limit N] [--include-unverified] [--include-archived] [--json]`: read-only BM25 search (SQLite FTS5 in memory, pure-Python BM25 fallback) over admitted notes. Use `--include-unverified` / `--include-archived` only when deliberately auditing or resolving notes; non-active hits are labeled `DO NOT APPLY` or `verify before applying`.
  - `python3 AGENTSPACE/scripts/as.py list-notes [--status S]` and `note-check [--strict]` (read-only): list declared vs effective statuses, stale Scope reasons, Topic collisions and broken/cyclic supersession links.
- **Migration and manual edits**: `scripts/notes-migrate.sh` sets a missing `Status` to `unverified` (never `active`) and fills `Current` from `Conclusion`. After upgrading, legacy notes lacking `Last verified` are effective `unverified` and drop out of `notes.md` until reviewed and promoted with `verify-note`. `scripts/refresh-note-index.sh` rebuilds `notes.md` deterministically (and syncs banners); run it after manual note header edits. All lifecycle mutations and `refresh-note-index.sh` rebuild the index together; note verbs auto-commit their note paths plus `notes.md` by path (`--no-commit` opts out).
- **Rules vs state facts**: notes record state-dependent facts and lessons (which can expire and therefore carry `Last verified`/`Scope`/`Source` rationale). Standing rules live in `rule/` and `AGENTS.md` Discipline: any rule tied to a specific workflow or tool (e.g. parallel lanes or resource locks) must state its applicability condition and be retired with explicit user confirmation once that workflow is deprecated — never leave dead rules as unconditional `[MUST]`s.

## register (custom modules)

- Register a recurring workflow only with user confirmation via `AGENTSPACE/scripts/register-module.sh <name> "<purpose>"` (`^[a-z0-9][a-z0-9-]*$`). Both `<name>.md` and `<name>/` must exist afterwards.
- To adopt pre-existing `<name>.md` or `<name>/` without creating anything use `--adopt <name> ["purpose"]`. `register.md` is rewritten only by scripts.

## handoff (session snapshots)

- Use handoffs only through `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or `agentspace-handoff` skill by name); never invoke internal extractor scripts directly or substitute platform compact.
- Before producing, refresh active plan `progress.md` Current state and run `AGENTSPACE/scripts/status.sh` for snapshot. Follow the skill's draft → strict check → finalize flow; commit `handoff/index.md` in the ledger.
