# AGENTSPACE v1.8.3

Upgrade from v1.8.2. Date: 2026-12-02

## Summary

- Doctor reports now identify the audited tree: a `snapshot:` header carries HEAD, a hash of the dirty set and the timestamp, and `[0]` groups dirty files by owner (plan:NNNN, iteration_NNNN, exp, notes, tests, examples, handoff, other) instead of printing one total.
- The external-reference scan no longer walks the gitignored data trees; `doctor.sh --data-links` is the opt-in report for absolute data symlinks, aggregated by area, with a relative-link suggestion.
- `complete-plan.sh` refuses while a linked iteration is still in the In-progress table; `mode.sh --list` ignores blank lines; base-plan and register-module scripts print the milestone commit hint.
- The audit feedback is mapped in this changelog: what was adopted, what 1.7/1.8 already covered, and what is deliberately declined.

## Changes

### [Fix] Doctor snapshot header and dirty-file owners

- **What**: after the `== AGENTSPACE doctor: … ==` line the script prints `snapshot: HEAD <sha> · dirty <N> file(s) <hash> · <date time>` (or `clean`), computed from `git rev-parse --short HEAD` and `git status --porcelain --untracked-files=all` piped through `git hash-object --stdin`. Under `[0]` it adds `[hint] dirty owners: …`, grouping paths by the object they belong to (a four-digit plan file becomes `plan:NNNN`, an iteration directory becomes `iteration_NNNN`; `exp/`, `notes/`, `tests/`, `examples/`, `handoff/` and everything else are the remaining groups) and listing the six largest groups.
- **Why**: the audit's report could not be compared with a later run because HEAD moved four times mid-audit, and “173 file(s)” did not say what to commit. The header pins the tree; the grouping names the owners. Hints never change the exit code.
- **Migration**: handled by step 8a (`scripts/doctor.sh`).

### [Fix] Data symlinks: pruned by default, aggregated on request

- **What**: `as_external_refs` in `scripts/lib.sh` prunes `exp/exp_data/`, `data/` and `iterations/*/data/` from its `find`, so runtime data links are no longer reported as external dependencies. The new `as_data_links` collects symlinks under those trees whose target is absolute; `doctor.sh --data-links` prints `[22] data symlinks` with the total, a per-area breakdown (`exp/exp_data/exp_NNNN`, `data`, `iterations/iteration_NNNN/data`) and three sample pairs. Relative data links are never listed.
- **Why**: in the audit, 1335 absolute container-path links under one experiment produced 355 duplicate external-ref findings and a five-minute NFS walk; the same-tree relative links were all valid. Data links are runtime data, not documentation dependencies, so they belong behind an explicit flag and should be rewritten relative.
- **Migration**: handled by step 8a (`scripts/doctor.sh`, `scripts/lib.sh`). A workspace with data links can run `doctor.sh --data-links` to list them; rewriting them is a workspace decision, never an automatic update action.

### [Fix] Flow hygiene

- **What**: `mode.sh --list` counts whitelist entries with `grep -vcE '^(#|[[:space:]]*$)'` (blank lines no longer count). `complete-plan.sh` reads the In-progress table of `iterations.md` and refuses with `still has N iteration(s) in the In progress table` while any row names this plan (full edition only; a light workspace has no iterations module). `new-base-plan.sh`, `activate-base-plan.sh`, `retire-base-plan.sh` and `register-module.sh` now print the same `Next [MUST]: ledger-commit now` hint as the other transition scripts, naming the files they wrote.
- **Why**: the audit found plan closure before child iterations were closed, a whitelist count inflated by blank lines, and four transition scripts whose writes had no milestone hint. The hard closure gate is narrow on purpose: the create→commit flow still works because the refusal only covers an open linked iteration.
- **Migration**: handled by step 8a (the five scripts above).

### [Docs] Doctor skill reflects the new report

- **What**: both `skills/agentspace-doctor/SKILL.md` editions document `doctor.sh [--fix] [--data-links]`, the `snapshot:` header, `[0]` owner grouping and `[19]-[22]` as report-only hints.
- **Why**: the skill is the audit procedure; a flag or section it does not name will not be used.

### [Feedback mapping] Audit report of a 1.6.1 workspace

- **Adopted**: snapshot header (HEAD / dirty-set hash / timestamp); owner grouping for dirty files; data-directory pruning and the `--data-links` view; `mode.sh` blank-line count; `complete-plan.sh` open-child-iteration refusal; commit hints for base-plan and register-module transitions; the doctor skill documentation update.
- **Already covered by 1.7/1.8**: commit gate for registered key repos (`commit-check.sh`), file-relative index links, `revise-iteration.sh` as the legal correction path, notes `Status`/`Current`/`Supersedes` and the note index, plan/run-log schema alignment, doctor content/data/plan-lifecycle/notes checks, light-edition guard.
- **Declined, with reason**: a mandatory ledger commit gate inside every transition script (the create→commit hint flow is the contract; a hard gate would deadlock sandbox tests and the update transaction) — the commit gate for registered code repos and doctor `[0]` remain the enforcement points; a single `lanes.json` state source (parallel lanes are deprecated in favor of native worktrees); SHA-reachability checks for notes (the plugin does not know a workspace's repository topology); automatic lane teardown (deprecated workflow); a persisted doctor baseline with delta/JSON output and tiered exit codes (it needs a new workspace state file and a user-owned approval flow; the snapshot header plus hints cover the immediate need, and changing the exit-code contract would break existing callers).

### [Tests]

- New `tests/t57-audit-feedback.sh` covers the snapshot header (clean vs dirty), owner grouping, default data-dir pruning, `--data-links` aggregation and samples, the `mode.sh --list` count, the `complete-plan.sh` refusal and the four commit hints. `t37` now proves the refusal fires and closes its probe iteration before completing the plan. `t14` plants its over-length description as a valid quoted scalar (v1.8.2 quotes every description).
