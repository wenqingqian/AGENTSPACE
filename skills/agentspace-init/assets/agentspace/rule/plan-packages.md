# Plan packages rules

## Package anatomy

- One task = one or more plans; numeric ids increase globally and are never reused. Every package lives permanently at `plan/NNNN-slug/` — there are no per-status `todo/`, `doing/` or `done/` subdirectories under `plan/`, and closing a plan never moves its directory.
- `plan/index.md` is the single source of truth for plan status, kind and `Parent` topology (columns `ID | Kind | Parent | Plan | Status | Created | Completed | Result | Contract | Link`). Root `plan.md` (`## Active` tree, `## Todo`, `## Done (last 10)` bullet view) is a script-built read-only projection rebuilt by `as.py render-plan-view`; never parse or edit it by hand. `progress.md` frontmatter `status` must match `index.md` `Status`.
- Required entries: `plan.md` (goal contract), `progress.md` (execution record), `content_index.md` (content registry) and `content/{config,examples,research,reports,runs}/` (each seeded with `.gitkeep`).
- Optional root documents are allow-listed only: `design.md`, `research.md`, `report.md` (required before closing an `exp-plan` or `research-plan`) and script-owned `revisions.md`. Never add other root Markdown files, and never place loose files directly under `content/`.
- Top-level plan packages (`dev-plan`, `exp-plan`, `research-plan`) are created by agents ONLY through the explicit `agentspace-plan` skill (`/agentspace-plan`), which owns user confirmation, template filling and `start-plan.sh` pinning; `agentspace` daily work and `agentspace-better-exp` design work never create packages directly. The `new-plan.sh` CLI below is the low-level command run inside that skill flow (or typed manually by the user in a shell), not an instruction for other skills to auto-create plans.
- `dev-plan` covers features, fixes, refactors, releases and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds; follow-up rounds stay in the same package. `research-plan` is a top-level research goal with a signed budget envelope that autonomously creates and completes nested child `dev-plan` and `exp-plan` packages (see `rule/research.md`).

## Scripts

```bash
AGENTSPACE/scripts/new-plan.sh "English title" [--kind dev|exp|research] [--claim NNNN] [--no-commit]
AGENTSPACE/scripts/start-plan.sh <id> [--no-commit]
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report> [--no-commit]
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path> [--no-commit]
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result" [--no-commit]
python3 AGENTSPACE/scripts/as.py render-plan-view [--no-commit]
```

- `new-plan.sh` creates packages directly in `plan/NNNN-slug/` and writes their row in `plan/index.md` (`Parent` is `-` for standalone plans). `--parent NNNN` (internal, requires owning research envelope authorization) attaches a child `dev-plan` or `exp-plan` to a `research-plan`; `research-plan` itself cannot have a parent (two-level nesting maximum).
- `complete-plan.sh` updates `progress.md` `status` and `plan/index.md` `Status`/`Completed`/`Result` in place and rebuilds root `plan.md`; it does not move directories. Packages closed or still open in pre-2.5 status subdirectories under `plan/` are moved once into flat `plan/NNNN-slug/` by the v2.5 update (`plan-flatten`).

## Contract and progress ownership

- Author draft `plan.md`, `progress.md` and `content_index.md` from templates before start. `start-plan.sh` validates `--phase ready` and pins `plan.md` SHA-256 in `plan/index.md` (`Contract` column).
- After start `plan.md` is user-owned: never edit it directly. Changes need an explicit user instruction naming the plan and exact H2 section, and go only through `revise-plan.sh` (`--content-file` body must not contain `##` H2 lines; validates before replacing; appends `R-N` to `revisions.md`; draft and done packages refuse). Record contract problems in `progress.md` Proposed contract changes and report the user.
- `progress.md` is agent-maintained from its template and keeps exact template H2 headings. `dev-plan` uses `Tasks` (`- [ ] T01 [AC-1] action`); `exp-plan` uses `Rounds` (script-generated from `runs.jsonl`); `research-plan` uses `Child plans` (script-generated from `plan/index.md` `Parent` rows, read-only) and never owns direct iterations. Shared H2s: `Current state` (include next steps in bullets), `Blockers and open questions`, `Proposed contract changes`, `Verification`, `Related iterations` (script-maintained), `Outcome`, `Log` (`- YYYY-MM-DD …` lines).
- `plan/index.md` `Status` and `progress.md` `status` must agree; only scripts change `Status` in `plan/index.md`. `complete-plan.sh` refuses while any linked iteration is still in progress.
- Exclusive child ownership: any plan whose `Parent` in `plan/index.md` is not `-` belongs only to that `research-plan`. Lifecycle verbs (`start-plan`, `complete-plan`, `revise-plan`, `add-plan-doc`, `new-iteration`, `close-iteration`, `record-run`) refuse external calls on child plans unless given `--by-research <parent-id>` and `--owner-token` matching the running envelope (or `--manual-takeover` when the envelope is stopped). Use research controller verbs inside the loop instead; never hand-edit a child `plan.md`.

## Completion gates (script-enforced)

`complete-plan.sh` validates `--phase complete` and refuses unless:
- All `Tasks` (`dev-plan`) are checked `- [x]` and reference the plan's `AC-N` ids (every AC has at least one task).
- `Verification` table has a row per `AC-N` with non-empty Check, Result `pass` (for `done`) and non-empty Evidence (not `pending` / `-`).
- `exp-plan` done closure has non-empty `Rounds` rows (`Round` matching `R-N`, all columns filled, result not `pending`, evidence not `-`) and a complete `report.md` with all template sections filled.
- `research-plan` closure requires `report.md` (all sections filled) and all `Child plans` rows in terminal statuses (`done`/`failed`/`abandoned`, cross-checked against `plan/index.md`); `research-plan` envelopes are stopped by `complete-plan.sh` before validation.
- All allow-listed optional documents present pass section/placeholder checks and all `Blockers` / `Current state` / `Outcome` sections carry content.

## content/ and content_index.md

- Categories are fixed: `config`, `examples`, `research`, `reports` (Git column `tracked`) and `runs` (Git column `local`, local-only and gitignored). Keep `Categories` table identical to template.
- One directory per run under `content/runs/r1/`, `r2/`, … holding inputs and outputs together; raw run files never enter ledger git. Never write run outputs into `iterations/`. Envelope scripts register a `content/runs/` directory bundle row (`local`, `script`) once so per-trial files inside it are covered.
- Register every file or bundle in `content_index.md` `## Entries` (`Path | Purpose | Source | Writer | Git | Status`): Path starts with `content/<category>/`, directory bundles end with `/` (registering `content/runs/` or `content/runs/r1/` covers its files), `Writer` is `user`/`agent`/`script`, `Git` is `tracked` or `local` matching category, `Status` is `active`/`superseded`/`generated`. Unregistered files make `plan-check.py` fail completion validation; never register `.gitkeep`.

## runs.jsonl run records (tracked) and generated Rounds

- Each package may hold git-tracked `runs.jsonl` (one JSON object per line; `new-plan.sh` seeds an empty file). Raw run logs stay local-only in `content/runs/`; `runs.jsonl` holds compact metrics, config hashes, commits and artifact sha256 hashes and IS committed to ledger git.
- Manual recording (allowed for standalone `exp-plan` runs not run by `run-trial`; requires owner token on child plans):
  ```bash
  python3 AGENTSPACE/scripts/as.py record-run <plan-id> --status keep|discard|crash|timeout|invalid --metrics '{"loss":1.2}' --primary-metric loss [--seed N] [--question "..."] [--config "..." | --config-file path] [--hypothesis-id H1] [--artifact content/runs/r1/out.log] [--no-render] --note "one-line lesson"
  python3 AGENTSPACE/scripts/as.py list-runs <plan-id> [--status keep] [--json]
  python3 AGENTSPACE/scripts/as.py compare-runs <plan-id> [--metric loss] [--direction lower] [--baseline R1] [--json]
  python3 AGENTSPACE/scripts/as.py check-decision <plan-id> --baseline R1 [--candidate R9] [--metric loss] [--direction lower] [--min-seeds 2] [--min-delta 0] [--paired|--envelope] [--json]
  python3 AGENTSPACE/scripts/as.py render-rounds <plan-id> [--no-commit]
  ```
- `record-run` assigns `run_id` `R1`, `R2`… (or explicit unused `R-N`), computes `config_hash`, hashes artifact files (`--artifact` inside workspace; ≤5 MB per file) and appends one JSON line under lock, then auto-commits `runs.jsonl` (and `progress.md` for exp). `--metrics` values must be finite numbers and `--primary-metric` must be a key of `--metrics`; `--note` is required. Child `runs.jsonl` records come primarily from `run-trial` (script-derived status and log-parsed metrics); never hand-edit `runs.jsonl`.
- For `exp-plan`, `progress.md` `## Rounds` is a generated read-only view from `runs.jsonl` (`R-N` id, question, config label/hash, status+metric result, `runs.jsonl <run_id>` evidence — never local-only `content/runs/` paths so fresh clones pass validation). Rebuild it with `as.py render-rounds`. Do not hand-edit generated rows.
- `check-decision` only recommends `adopt` / `reject` / `inconclusive` with reasons (final decision stays with the user; never auto-resets code or edits `plan.md`). Default legacy mode keeps backwards compatibility; pass `--paired` (or `--envelope` inside a budget envelope) to compare one candidate arm (`--candidate <run_id>` selects that arm's config group, never averaging unrelated configs together) with paired-by-seed 95% confidence intervals (`min_seeds` defaults to 3 in envelope/paired mode; `adopt` needs CI lower bound > 0 and >= `min_delta`). Holdout runs (`run-trial --holdout`) are excluded from `check-decision` candidate pools by default so holdout scores never guide screening.
