# Plan packages — rules and procedures

Read when creating, starting, revising, completing or inspecting a plan package under `AGENTSPACE/plan/`.

## Package anatomy

- One task = one or more plans; numeric ids increase globally and are never reused. Standard directories under `plan/todo/NNNN-slug/` (open) and `plan/done/NNNN-slug/` (closed).
- Required files: `plan.md` (contract), `progress.md` (execution record), `content_index.md` (content registry), and fixed `content/{config,examples,research,reports,runs}/` (each starts with `.gitkeep`).
- Optional root Markdown is allow-listed only: `design.md`, `research.md`, `report.md` (`report.md` required for `exp-plan` completion), and script-owned `revisions.md`. Never add other root Markdown files. `content/` root holds category directories only.
- `dev-plan` covers features, fixes, refactors, releases and structural changes. `exp-plan` covers one experiment goal with hypotheses, decision rules and rounds; follow-up rounds stay in the same package. Use `agentspace-better-exp` for experiment design and `agentspace-better-exp-report` for reports.

## Scripts

```bash
AGENTSPACE/scripts/new-plan.sh "English title" [--kind dev|exp] [--claim NNNN] [--no-commit]
AGENTSPACE/scripts/start-plan.sh <id> [--no-commit]
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report> [--no-commit]
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path> [--no-commit]
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result" [--no-commit]
```

Add a `design.md` / `research.md` / `report.md` document only via `add-plan-doc.sh`; fill it from its template sections before completing the plan.

## Contract versus progress ownership

- `plan.md` is user-owned once started. Before `start-plan.sh` the agent fills draft `plan.md`, `progress.md` and `content_index.md` from templates (no unresolved `{{...}}`, `TODO` or `TBD` placeholders in `plan.md`). `start-plan.sh` validates `--phase ready` and pins the SHA-256 of `plan.md` in `plan/index.md`.
- After activation the agent never edits `plan.md` directly. A change is allowed only when the user explicitly names the plan and the exact section, and then only through `revise-plan.sh` (requires `--content-file` body without `##` H2 headings; validates before replacing and appends `R-N` to `revisions.md`; draft and done packages refuse).
- `progress.md` is agent-maintained from its template and keeps the exact template H2 headings. Keep `Current state` updated with how far it got and next steps in its bullets; keep `Tasks` (`- [ ] T01 [AC-1] action`) or `Rounds` (`exp-plan`) current; use `Blockers and open questions` and `Proposed contract changes` (`- None.` when none). Do not edit `plan.md` to fix contract problems.
- Completion (`complete-plan.sh <id> done "result"`): requires all linked iterations closed, `plan.md` hash unchanged from pin, `status: active` in `progress.md`, all `Tasks` checked `[x]`, every `AC-N` in `Verification` marked `pass` with real Evidence (no `pending`), `Rounds` non-empty for done `exp-plan`, `report.md` complete for `exp-plan`, all optional docs filled, and every file under `content/` registered in `content_index.md`. Close all iterations before completing; `done` packages are immutable.

## `content/` and `content_index.md`

- Standard categories: `config`, `examples`, `research`, `reports` (Git policy `tracked`, kept with plan) and `runs` (Git policy `local`, local-only and gitignored by `.gitignore` rules `plan/*/*/content/runs/*` with `!.gitkeep`).
- Put run inputs and outputs together in one directory per run: `content/runs/r1/`, `content/runs/r2/`, etc. Never commit run outputs to ledger git and never place loose files directly under `content/` root.
- Register every logical file or directory bundle in `content_index.md` under `## Entries` (`Path | Purpose | Source | Writer | Git | Status`):
  - Path starts with `content/<category>/`; directory bundles end with `/` (e.g. `content/runs/r1/` covers every file inside).
  - `Writer` is `user`, `agent` or `script`; `Git` matches category policy (`tracked` or `local`); `Status` is `active`, `superseded` or `generated`; never register `.gitkeep`.
  - Keep `Categories` table identical to schema defaults (do not edit it).
- Cross-references use ids `plan:NNNN` / `iteration_NNNN` (never `latest` links or hard-coded `plan/todo` paths in durable records). `progress.md` links to iteration readmes are maintained by scripts (`Related iterations`).
