# Module, notes and handoff rules

## env, data and utils

- `env.md` is the single source of truth for how the project runs. Update it the same day environment facts change (machine, conda/container, Python path, dependencies) and commit by path.
- `data` (shared inputs) and `utils` (ledger-reading tools) are on-demand modules in full workspaces, enabled or disabled only with user confirmation:
  - `AGENTSPACE/scripts/optional-module.sh enable data|utils` creates `<name>.md` and `<name>/` (refuses if already present).
  - Register entries in `data.md` / `utils.md` per its table columns and group files by topic under `<name>/<topic>/`.
  - `AGENTSPACE/scripts/optional-module.sh disable data|utils` refuses while table data rows or non-`.gitkeep` files exist.
  - Shared outputs reused across plans are registered in `data.md`; ordinary run output stays in the plan package `content/runs/`.

## notes

- Distill transferable lessons from `templates/note.md` when a plan completes or a durable pitfall appears.
- Required fields: `> Source:` naming an existing `plan:NNNN` or `iteration_NNNN`; `> Tags:` lowercase ASCII slash-separated; `> Status:` and `> Current:` per template. For an `iteration_NNNN` source, link the iteration readme in `## Details`.
- `notes.md` is rewritten only by scripts; keep its takeaway in sync with `Current` using `AGENTSPACE/scripts/refresh-note-index.sh` (and `notes-migrate.sh` for legacy notes missing `Status`/`Current` fields). Commit note files together with `notes.md`.

## register (custom modules)

- Register a recurring workflow only with user confirmation via `AGENTSPACE/scripts/register-module.sh <name> "<purpose>"` (`^[a-z0-9][a-z0-9-]*$`). Both `<name>.md` and `<name>/` must exist afterwards.
- To adopt pre-existing `<name>.md` or `<name>/` without creating anything use `--adopt <name> ["purpose"]`. `register.md` is rewritten only by scripts.

## handoff (session snapshots)

- Use handoffs only through `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or `agentspace-handoff` skill by name); never invoke internal extractor scripts directly or substitute platform compact.
- Before producing, refresh active plan `progress.md` Current state and run `AGENTSPACE/scripts/status.sh` for snapshot. Follow the skill's draft → strict check → finalize flow; commit `handoff/index.md` in the ledger.
