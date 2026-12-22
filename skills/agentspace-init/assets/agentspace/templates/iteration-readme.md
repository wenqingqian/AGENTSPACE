# iteration_{{ID}} {{TITLE}}

> plan: {{PLAN_ID}}
> Status: in progress
> Created: {{DATE}}

## Goal

<!-- What this code change accomplishes toward the plan. Daily execution state, next steps and task progress
     live in the parent plan's progress.md (Current state / Tasks), not repeated here. -->

## Code changes

<!-- Touched host files (one `- path/to/file` line each) or module-level summary of what changed.
     Diffs are replayed from the host start/end commits recorded in Environment:
     git -C <host> diff <start commit>..<end commit>
     Never save patch copies under data/ (iterations/*/data/ is gitignored and never committed). -->

## Environment

<!-- Reference environment rows in env.md.
     The host start/end commits are recorded by the scripts automatically (one line at creation, one at close).
     Commit host code before closing so the start..end range covers this iteration's change.
     Parallel rounds register their permanent PR-bookkeeping anchors in this section:
     one line per repo, <repo> <worktree branch>:<base-sha> (the mainline base point when the worktree was created; mainline stays reachable forever). -->

## Result

<!-- metrics / conclusion; required before closing the iteration -->
<!-- Experiment runs and their raw artifacts live in the plan package: run rows in progress.md (Rounds for exp-plan)
     and files under content/runs/r<N>/ (local-only, gitignored).
     Parallel rounds write the verification tier and its rationale here before execution,
     and each repo's squash SHA after merging (an empty-net-diff merge is recorded as no-op). -->

## Log

<!-- append-only: append one line per work session or milestone (host commit SHA, merge anchor), never modify historical lines.
     Exception: a discovered factual error is corrected in place (smallest edit) and
     recorded with a `- <date> corrected: … (evidence: …)` line here (three-tier rule). -->
- {{DATE}} created
