# Iteration rules

## Lifecycle and scripts

- Iterations exist in full workspaces only; light workspaces refuse with an expand hint. One iteration is one code state change belonging to exactly one active plan (create after user confirmation, only for meaningful code changes). One plan may span several iterations.

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "iteration content" [--no-commit]
AGENTSPACE/scripts/close-iteration.sh <id> "one-line result" [--no-commit]
AGENTSPACE/scripts/revise-iteration.sh <id> [--summary "…"] [--result "…"] --evidence <source> [--no-commit] [--dry-run]
```

- `new-iteration.sh` requires active `progress.md` in the plan package, links the iteration in `progress.md` `Related iterations` (never in `plan.md`), records `> host start commit:` in readme `Environment` when host is a git repo, updates `iterations.md` and `iterations/index.md` and flips local-only `iterations/latest` symlink. It does not create `data/`.
- Close requires `> Status: in progress` and real non-comment text under `## Result`. `close-iteration.sh` records `> host end commit:` below start SHA, updates both iteration tables, freezes status, appends Log line to readme and appends `- <date> iteration_<id> closed: <result>` to parent `progress.md` `Log`. Only scripts move rows between `iterations.md` tables — never hand-edit them; correct cells via `revise-iteration.sh` with `--evidence`.

## Readme anchor sections

- `progress.md` is the single daily status surface (Current state, Tasks, Verification). Iteration readme holds only `Goal`, `Code changes`, `Environment`, `Result`, `Log`.
- `Environment` records host start/end commit SHAs automatically. Replay code changes with `git -C <host> diff <start>..<end>`; commit host code before closing so the range covers it. Never save `diff-*.patch` or run outputs into `iterations/iteration_NNNN/data/` (gitignored legacy directory).
- `Result` carries short conclusion/metrics and merge SHAs; fill it before closing (placeholder-only sections are rejected). `Log` is append-only.

## Parallel worktrees (native host worktrees)

- Use host native worktrees. For an embedded host repo (ledger inside code repo) add `worktrees/` to its `.gitignore` before creating worktrees.
- A worktree checkout has no `AGENTSPACE/` of its own: call ledger scripts and `commit-check.sh` through the project root holding the ledger. Merge back as one squash commit per repo per plan after absorbing mainline and re-running tests; record squash SHAs in `Result`. Scripts handle their own internal `.scripts.lock` locking automatically; never create `.locks/` or resource lock folders by hand.

Run records for plan experiments go in git-tracked `<package>/runs.jsonl` via `as.py record-run`; raw iteration experiment outputs stay in the parent plan's local-only `content/runs/`.
