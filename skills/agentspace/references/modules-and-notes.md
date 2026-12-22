# env, data/utils, notes, register and handoff

Read when updating environment facts, on-demand modules, notes, custom modules or session handoffs.

## env.md, data and utils

- `env.md` is the single source of truth for how the project runs (container/conda/GPU or plain local toolchain, key dependency versions, env vars/mounts). Update it the same day the environment changes; commit `env.md` by path.
- On-demand modules (`data` for shared inputs, `utils` for tools that read/write this ledger):
  - Enable only with user confirmation: `AGENTSPACE/scripts/optional-module.sh enable data|utils` (creates entry file from `templates/entry-<name>.md` and directory; refuses if already present). Auto-commits `<name>.md`.
  - Register entries in `data.md` / `utils.md` following `templates/entry-<name>.md` table; organize files by topic under `<name>/<topic>/`, never flat loose files.
  - Disable only with user confirmation when module holds nothing (no table data rows, no files besides `.gitkeep`): `AGENTSPACE/scripts/optional-module.sh disable data|utils`. Auto-commits removal and `register.md` cleanup.
  - An output that becomes a shared input across plans is registered in `data.md`; ordinary run outputs stay in the plan package's `content/runs/`.

## notes

- Use `templates/note.md` for transferable lessons (pitfalls, verified environment quirks, reusable design conclusions); distill at plan completion and when a durable pitfall appears.
- Every note requires `> Source: plan:NNNN` or `> Source: iteration_NNNN` naming an id that exists in the workspace; for `iteration_NNNN` sources also link the iteration readme in `## Details`. Use lowercase ASCII slash-separated `Tags`.
- Notes carry `Status` / `Current` fields in current templates: keep `Current` (one-line takeaway) mirrored to the `notes.md` row — run `AGENTSPACE/scripts/refresh-note-index.sh` to mirror script-side or let the script update `notes.md` where provided; never hand-edit `notes.md` table rows.
- Agent commits note files and `notes.md` together at milestone (notes written is an agent milestone; tell the user).

## register.md (custom modules)

- Add a recurring workflow module only with user confirmation: `AGENTSPACE/scripts/register-module.sh <name> "<purpose>"` creates `<name>.md` from `templates/module-entry.md`, `<name>/.gitkeep`, and inserts a row in `register.md` (auto-commits those three).
- Adopt an existing unregistered module without creating anything: `AGENTSPACE/scripts/register-module.sh --adopt <name> ["purpose"]` (requires `<name>.md` or `<name>/` present; commits `register.md` only).
- Module name must match `^[a-z0-9][a-z0-9-]*$`. Both halves `<name>.md` + `<name>/` must exist afterwards for doctor consistency.

## handoff (session snapshots)

- One-time context snapshots for the next session; never a substitute for updating `progress.md` Current state.
- Only through user-facing interfaces: `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (or `agentspace-handoff` skill). Never invoke extractor scripts directly by hand or use platform compact as a substitute.
- Produce flow updates `progress.md` Current state first, drafts in `handoff/.drafts/` (gitignored), checks strictly, finalizes into `handoff/handoff_<name>.md` + `handoff/index.md` row; commit `handoff/index.md` in ledger. Consume flow reads index, reads snapshot, consumes/destroys one-shot snapshot per lifecycle script rules and leaves `handoff/index.md` consistent.
