# Plan packages rules

## Package anatomy

- One task = one or more plans; numeric ids increase globally and are never reused. Open packages live in `plan/todo/NNNN-slug/`, closed ones in `plan/done/NNNN-slug/`.
- Required entries: `plan.md` (goal contract), `progress.md` (execution record), `content_index.md` (content registry) and `content/{config,examples,research,reports,runs}/` (each seeded with `.gitkeep`).
- Optional root documents are allow-listed only: `design.md`, `research.md`, `report.md` (required before closing an `exp-plan`) and script-owned `revisions.md`. Never add other root Markdown files, and never place loose files directly under `content/`.
- `dev-plan` covers features, fixes, refactors, releases and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds; follow-up rounds stay in the same package. Use `agentspace-better-exp` for design alignment and `agentspace-better-exp-report` for reports; there is no separate exp or base-plan module.

## Scripts

```bash
AGENTSPACE/scripts/new-plan.sh "English title" [--kind dev|exp] [--claim NNNN] [--no-commit]
AGENTSPACE/scripts/start-plan.sh <id> [--no-commit]
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report> [--no-commit]
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path> [--no-commit]
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result" [--no-commit]
```

## Contract and progress ownership

- Author draft `plan.md`, `progress.md` and `content_index.md` from templates before start. `start-plan.sh` validates `--phase ready` and pins `plan.md` SHA-256 in `plan/index.md`.
- After start `plan.md` is user-owned: never edit it directly. Changes need an explicit user instruction naming the plan and exact H2 section, and go only through `revise-plan.sh` (`--content-file` body must not contain `##` H2 lines; validates before replacing; appends `R-N` to `revisions.md`; draft and done packages refuse). Record contract problems in `progress.md` Proposed contract changes and report the user.
- `progress.md` is agent-maintained from its template and keeps exact template H2 headings: `Current state` (include next steps in bullets), `Tasks` (`- [ ] T01 [AC-1] action`) or `Rounds` (`exp-plan`), `Blockers and open questions`, `Proposed contract changes`, `Verification`, `Related iterations` (script-maintained), `Outcome`, `Log` (`- YYYY-MM-DD …` lines).
- `plan/todo` or `plan/done` location, `progress.md` `status` frontmatter and `plan.md` / `plan/index.md` rows must agree; only scripts change them. `complete-plan.sh` refuses while any linked iteration is still in progress.

## Completion gates (script-enforced)

`complete-plan.sh` validates `--phase complete` and refuses unless:
- All `Tasks` are checked `- [x]` and reference the plan's `AC-N` ids (every AC has at least one task).
- `Verification` table has a row per `AC-N` with non-empty Check, Result `pass` (for `done`) and non-empty Evidence (not `pending` / `-`).
- `exp-plan` done closure has non-empty `Rounds` rows (`Round` matching `R-N`, all columns filled, result not `pending`, evidence not `-`) and a complete `report.md` with all template sections filled.
- All allow-listed optional documents present pass section/placeholder checks and all `Blockers` / `Current state` / `Outcome` sections carry content.

## content/ and content_index.md

- Categories are fixed: `config`, `examples`, `research`, `reports` (Git column `tracked`) and `runs` (Git column `local`, local-only and gitignored). Keep `Categories` table identical to template.
- One directory per run under `content/runs/r1/`, `r2/`, … holding inputs and outputs together; raw run files never enter ledger git. Never write run outputs into `iterations/`.
- Register every file or bundle in `content_index.md` `## Entries` (`Path | Purpose | Source | Writer | Git | Status`): Path starts with `content/<category>/`, directory bundles end with `/` (registering `content/runs/r1/` covers its files), `Writer` is `user`/`agent`/`script`, `Git` is `tracked` or `local` matching category, `Status` is `active`/`superseded`/`generated`. Unregistered files make `plan-check.py` fail completion validation; never register `.gitkeep`.
