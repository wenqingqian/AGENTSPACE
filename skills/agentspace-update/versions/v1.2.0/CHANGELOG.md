# AGENTSPACE v1.2.0

Upgrade from v1.1.0. Date: 2026-09-07

## Summary

- **New `AGENTSPACE/scripts/parallel-workspace.sh` (coordination agent workspace table)**: shared plan state table (PLAN rows, states doing/test/merge) + asynchronous notes (MSG rows, point-to-point or `all` broadcast); a single file lock covers the whole operation + per-write atomic mv; the merge state is exclusive across the whole table (short-window iron rule: at most one plan holds merge; an occupied slot waits 60 seconds and rechecks once); a MERGELOCK timestamp older than 15 minutes is judged stale and the slot automatically reverts to doing and is taken over. Data file `AGENTSPACE/.agentspace-parallel-workspace.txt` (inside the ledger, gitignored).
- **`AGENTSPACE/.gitignore` gains a `.agentspace-parallel-workspace.txt` line**: the runtime data file must be kept out of git — brought in automatically by step 8a's wholesale .gitignore replacement, no manual action (exact line below).
- **Four enhancements to the agentspace-parallel skill (plugin-side skill text only)**: (1) fixed worktree path MUST (iron rule 1 + §3: only `<项目根>/worktrees/<plan-id>/<repo名>`, any other location is forbidden); (2) history-rewrite detection (§7a + §8.1: `git merge-base --is-ancestor <base> <主线>`, pure metadata rewrite → re-point the anchor and continue, a rewrite that changed content → the normal absorb path; by itself it never constitutes a freeze); (3) two report-layer hook points around merge-back (§4 wrap-up: full-dimension commit-gate semantic review of the swimlane's full diff, report layer does not block; §8.1 step 4 after merge-back: code-clean batch comment review, report-only); (4) new §6.5 coordination agent workspace (coordination table registration: `--init` at start / `--remove` at wrap-up are MUSTs, the rest as needed). **No workspace migration action.**
- This version changes no module list, structure tree, template, or table schema; **AGENTS.md has no text operations (no step 8b in this version)**.

## Changes

### [Addition] scripts/parallel-workspace.sh (coordination agent workspace table)

- **What**: the workspace gains a 13th script `AGENTSPACE/scripts/parallel-workspace.sh`, called by the agentspace-parallel skill §6.5. Line-oriented data file `AGENTSPACE/.agentspace-parallel-workspace.txt` (`|`-separated; free text is stored escaped via as_cell and rendered as-is on read), two kinds of rows:

  ```
  PLAN|<plan_id>|<state>|<plan_desc>|<any_info>     plan_id 数字 0001 形(as_norm_id); state ∈ {doing,test,merge}
  MSG|<src_plan_id>|<dst_plan_id|all>|<iso_time>|<msg>
  ```

  API: `--init <id> <desc> [info]` (register; a duplicate id is an error) / `--remove <id>` (delete the row and cascade-clear all MSG rows of that plan) / `--show [--state s] [--plan id]` (filtered print; reads happen inside the lock too, consistent snapshot) / `--update <id> [--any_info x] [--state doing|test] [--plan_desc x]` (`--state merge` is forbidden here — merge can only be entered via `--merge`) / `--merge <id>` (merge state exclusive; if already merge, idempotent success; if occupied, release the lock, sleep 60 seconds and recheck once, and if still occupied report the occupant and exit non-zero) / `--send --src <id> --dst <id|all> --msg x` / `--recv <id>` (`--revc` compatible alias) / `--withdraw <id>` (withdraw MSG rows you sent). A MERGELOCK timestamp row older than 900 seconds is judged stale: the next `--merge` automatically reverts the occupant to doing, warns, and treats the slot as free.
- **Why**: multi-agent parallel swimlanes need cross-session shared state and asynchronous notes, but the ledger files (plan/iterations indexes) are a scripts-only bookkeeping surface and should not carry high-frequency runtime state; a separate data file + a single lock + atomic writes separate runtime state from the bookkeeping surface. At most one merge state across the table; the short-window iron rule guarantees others are not blocked; stale takeover solves "the merge slot stays stuck forever after the agent holding it dies" (the lock layer had stale recovery; the table layer previously did not).
- **Migration**: **handled by step 8a — all `scripts/*.sh` are replaced wholesale by the canonical asset**, `parallel-workspace.sh` lands in `AGENTSPACE/scripts/` with that step; the only script actually new in this version is this one, and the other twelve scripts are byte-identical to v1.1.0. No manual workspace operation.
- **Structure tree / scripts list (exact lines)**: the `结构` code block in `AGENTSPACE/AGENTS.md` **gains no line and loses no line** (scripts/ remains a single-line entry; no new module in this version). The only change to the structure list is one exact record added to `files` in `versions/v1.2.0/architecture.json`:

  ```json
  "scripts/parallel-workspace.sh": {
    "type": "script",
    "managedBy": "plugin"
  }
  ```

### [Addition] .gitignore: coordination table data file line

- **What**: at the end of `AGENTSPACE/.gitignore` (after the handoff block) append a new block, exact text:

  ```gitignore
  # ---- 并行协同工作区表(运行数据; 由 scripts/parallel-workspace.sh 维护, 不入 git) ----
  .agentspace-parallel-workspace.txt
  ```

- **Why**: the data file is runtime state living inside the ledger directory; without blocking it, one `git add -A` would sweep it into the ledger repo (same rationale as the lock-directory gitignore).
- **Migration**: **handled by step 8a — `.gitignore` is replaced wholesale by the canonical asset**, and the line comes in with the replacement. No manual action.

### [Behavior] agentspace-parallel skill four enhancements (plugin-side skill text only)

- **What**: `skills/agentspace-parallel/SKILL.md` and `SKILL.zh-CN.md` enhanced in four places: (1) iron rule 1 and §3 establish the fixed worktree path `<项目根>/worktrees/<plan-id>/<repo名>` as [MUST] (any other location is forbidden — an ad-hoc path resolved from the cwd would create worktrees in strange places); (2) the §7a gap profile and §8.1 step 3 gain a [MUST] history-rewrite detection (`git merge-base --is-ancestor <base> <主线>`; pure metadata rewrite → report to the user + re-point the swimlane base anchor + continue; content rewritten → the normal absorb path; by itself it never triggers a §7h freeze); (3) two report-layer hook points — §4 wrap-up [entering §8.1 merge-back] runs a full-dimension commit-gate semantic review on the swimlane's full diff (report-only, non-blocking; the §8.1 commit gate keeps the blocking duty), §8.1 step 4 [after the merge-back is accepted] runs the code-clean batch comment review (multi-subagent full comment sweep, report-only, fixes in a separate commit); (4) new §6.5 coordination agent workspace: startup (§3 spin-up) [MUST] `--init`, wrap-up [MUST] `--remove`, `--show`/`--send`/`--recv` on demand with no mandatory polling; merge-back goes through the script's merge state and obeys the short-window iron rule.
- **Why**: worktree location drift, anchor invalidation after mainline history rewriting, and the lack of review hook points for comment hygiene and commit quality in the merge-back window are all real pitfalls of parallel scenarios; the coordination table upgrades multi-agent parallelism from "everyone doing their own thing" to something visible and coordinatable.
- **Migration**: **plugin-side skill text only — this block requires no workspace migration action.** The four enhancements have no corresponding workspace files: do not create, edit, or look for any workspace file for them. (The workspace's parallel-workspace.sh is landed by step 8a in the first block above.)

### [Fix] structure tree, templates, module list, table schema, AGENTS.md: no changes

- **What**: this version adds no module, removes no module, changes no table column. The `结构` code block in `AGENTSPACE/AGENTS.md` gains no line and loses no line; the five `templates/*.md` are identical to v1.1.0; `versions/v1.2.0/architecture.json` differs from v1.1.0 only in the version field and the new `scripts/parallel-workspace.sh` entry in `files`. (The assets' lib.sh in this batch only received comment-hygiene fixes, with no behavior change.)
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.0; leave the workspace as is and report.
