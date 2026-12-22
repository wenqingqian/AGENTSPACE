# Iterations — code-change anchors

Read when opening, working on, correcting or closing an iteration under `AGENTSPACE/iterations/`.

## Lifecycle and commands

- An iteration is one code state change inside an active `dev-plan` (or linked implementation step), belongs to exactly one active plan, and closes once results are on disk. Create only with user confirmation and for meaningful code changes. One plan may span several iterations.
- Module availability: iterations exist only in full workspaces; light workspaces refuse with a hint to run `/agentspace-update`.

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "iteration content" [--no-commit]
AGENTSPACE/scripts/close-iteration.sh <id> "one-line result" [--no-commit]
AGENTSPACE/scripts/revise-iteration.sh <id> [--summary "…"] [--result "…"] --evidence <source> [--no-commit] [--dry-run]
```

- `new-iteration.sh` allocates global `NNNN` id, writes `iterations/iteration_NNNN/readme.md` (and flips local-only `iterations/latest` symlink, never committed), inserts `In progress` rows in `iterations.md` and `iterations/index.md`, records `> host start commit: <sha>` in readme `Environment` when host is a git repo, and appends a link under `progress.md` `Related iterations`. It never creates `data/` and never edits pinned `plan.md`.
- Close gate: readme `> Status: in progress` and non-comment content under `## Result` (keeping template comments is fine). `close-iteration.sh` inserts `> host end commit: <sha>` below start SHA, moves row to `Recently done (last 10)`, updates `iterations/index.md` (`done`, date, result), marks readme `> Status: done (<date>)`, appends close line to readme and appends `- <date> iteration_<id> closed: <result>` to parent plan `progress.md` `Log`. Scripts auto-commit these paths (`--no-commit` opts out).
- `revise-iteration.sh` corrects script-maintained Summary/Result cells after the fact (never hand-edit `iterations.md` / `iterations/index.md`); requires `--evidence` and writes a `corrected:` line with evidence.

## Readme sections (single daily status surface is progress.md)

- `## Goal` — what this code change accomplishes toward the plan.
- `## Code changes` — touched host file paths (`- path/to/file`) or short module summary. Diffs are replayed via `git -C <host> diff <start>..<end>` using `Environment` SHAs — never save patch files into gitignored `data/`. Commit host code before closing so `start..end` covers the change.
- `## Environment` — host start/end SHAs (script-managed), env.md row references and parallel anchors.
- `## Result` — short conclusion / metrics and merge squash SHAs (required before close).
- `## Log` — append-only dated lines (never rewrite historical lines; corrections follow Discipline evidence rule).

## Parallel code changes (native worktrees)

- Default route is host native worktrees (see Discipline `[MUST] Parallel work`). A worktree checkout does not contain `AGENTSPACE/`: call ledger scripts and `commit-check.sh` through the project root that holds `AGENTSPACE/`.
- Record worktree branch/base anchors in iteration readme `Environment`: one line per repo `<repo> <worktree branch>:<base-sha>` (mainline base point when created; keep mainline reachable). Merge back as one squash commit per repo per plan after absorbing mainline and re-running tests, and record each repo's squash SHA in readme `Result`. Coordinate cross-plan ledger writes via `.locks/` and `as_lock`.
