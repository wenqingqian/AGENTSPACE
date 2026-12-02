# iteration_{{ID}} {{TITLE}}

> plan: {{PLAN_ID}}
> Status: in progress
> Created: {{DATE}}

## Current state · next steps

<!-- session-resume block: before ending every work session update "how far it got / where it is stuck / what comes next".
     This is the entry point for a new session to recover context; the section freezes once the iteration closes. -->

## Goal

<!-- What this round of code/state change must accomplish (an intermediate step toward a feature, possibly with experiment verification) -->

## Code changes (diff)

<!-- What changed relative to the previous round (code / config / data / environment).
     For a key code change, save the host repo diff into data/:
     git -C <host> diff <start commit>..<end commit> > data/diff-<start>..<end>.patch
     and register the diff file below.
     Also list the file paths this round touched (one per line) for later retrieval:
     - file: path/to/file.py
     - file: path/to/other.cfg -->

## Related experiments

<!-- appended automatically by new-exp.sh (the exps linked to this iteration), do not edit by hand -->

## Environment

<!-- Reference the environment rows in env.md.
     The host start/end commits are recorded by the scripts automatically (one line at creation, one at close).
     When the host has uncommitted changes, save the diff into data/: git -C <host> diff > data/code.diff
     Parallel rounds register their permanent PR-bookkeeping anchors in this section:
     one line per repo, <repo> <worktree branch>:<base-sha> (the mainline base point when the worktree was created; mainline stays reachable forever). -->

## Run log

<!-- One line per run: params / config / result / run dir. Runs of the same kind share one table; append grouped tables as needed.
     Artifacts go under iteration_NNNN/data/runs/r<N>/ (one directory per run, inputs and outputs together);
     directory names are fixed as r1, r2 …, matching the readme rows one to one. -->
| Round | Params / config | Result | Run dir |
| --- | --- | --- | --- |

## Result

<!-- metrics / conclusion; required before closing the iteration -->
<!-- Parallel rounds append here: the verification tier and its rationale are written down in this section before execution;
     after merging, register each repo's squash SHA (permanent anchor); an empty-net-diff merge is recorded as no-op. -->

## Data artifacts

<!-- What each file under data/ is and how it was produced (experiment artifacts + code diff).
     data/ is kept locally in full, shielded by gitignore, never committed.
     Every path named here must exist; doctor [19] reports a missing artifact. -->

## Log

<!-- append-only: append one line per work session, never modify historical lines.
     Exception: a discovered factual error is corrected in place (smallest edit) and
     recorded with a `- <date> corrected: … (evidence: …)` line here (three-tier rule).
     Parallel rounds' temporary anchors (worktree branch HEAD / the base point after absorbing mainline) are recorded here and expire once the merge is cleaned up. -->
- {{DATE}} created
