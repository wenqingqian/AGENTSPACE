# AGENTSPACE v0.5.3

Upgrade from v0.5.2. Date: 2026-08-11

## Summary

- **status recent-activity section restructure (soft/hard layering revisited)**: `## 近期动态` is split into four `###` sections — mainline (soft slot, 2-3 sentences synthesized by a subagent) / code commits (host repository commit stream + per-commit mechanical facts stat/correlated back-reference + summary soft slot) / workspace events (the former event stream, cap 10) / ledger (agentspace bookkeeping commits, cap 5). Host-repository commits (the real code changes corresponding to an iteration) enter the list for the first time, and are correlated back to iteration/plan via the host commit SHA recorded by close-iteration.
- **session entry "recently closed" anchor**: the most recently closed iteration gets one line with everything — title / close date / host end commit SHA; when there is no in-progress task it is the context anchor for resuming a session.
- **/agentspace-status version gate**: when the workspace script version lags the plugin, output a fixed warning line + present the old format as-is (no more silent concatenation) — the blind spot of old workspaces producing old-format output under a new plugin can only be caught on the skill side.
- **3 fixes from third-party verification merged** (eacbeda): whitelist entry input normalization (cd -P), soft-warning blank line, doctor [13] small-file exemption note not counted.
- No structural changes (no AGENTS.md / module structure changes).

## Changes

### [Feature] status.sh recent activity in four sections: mainline / code commits / workspace events / ledger
- **What**: `## 近期动态` changes from a single interleaved timeline to four `###` sections:
  - `### 主线` — soft slot, placeholder `- 近期主线: —`, the command side has a subagent synthesize 2-3 sentences (what the recent activity as a whole means);
  - `### 代码提交 (宿主仓库 · 最近 5 条)` — host repository `git log -5` (excluding AGENTSPACE paths), three lines per commit block: `- <sha> · <日期> · <主题>` / `  改动: <N> files, +A/-D · 关联: <iteration_N · plan:XXXX 标题>|—` (SHA back-referenced against the `> 宿主起始/结束 commit:` records in iterations/iteration_*/readme.md) / `  概括[<sha>]: —` (soft slot, subagent analyzes 2-3 sentences per SHA, failure keeps —);
  - `### 工作区事件 (最近 10 条)` — the former event stream (plan/iteration/notes/handoff index date columns), reverse date order within the section, cap 10;
  - `### 台账 (agentspace 记账 · 最近 5 条)` — the former commit summary stream (type prefixes mapped to Chinese labels), cap 5.
  - Host detection is the same as close-iteration's as_host_head (the AS_ROOT parent directory is inside a git work tree, toplevel taken as the root); non-git host → `(无宿主仓库)` empty state.
- **Why**: Recent activity is the workbench's "current focus" section — ledger commits only have bookkeeping meaning, and the real code changes (host-repository commits corresponding to an iteration) were previously completely invisible; and a single-line timeline cannot carry a summary of "what these commits are doing". Soft/hard layering: slots/stat/correlation are hard (testable), summaries/mainline are soft (agent analysis).
- **Migration**: handled by step 8a (scripts/status.sh fully replaced).

### [Feature] /agentspace-status version gate (skill side)
- **What**: SKILL.md/zh-CN step 0: first read `AGENTSPACE/.agentspace-version.json`'s version and compare it with the plugin version; when they differ or the file is missing, present the status.sh output as-is with the fixed line `⚠ 工作区脚本 v<ws> 落后于插件 v<plugin> — 以下为旧版格式输出, 建议先运行 /agentspace-update` as a prefix, skipping subagent synthesis and placeholder replacement.
- **Why**: The workspace script is a workspace-side asset and is only updated by /agentspace-update; an old workspace under a new plugin produces old-format output, and the old script itself cannot warn about drift (the v0.5.0+ drift soft warning exists only in updated scripts) — this once caused users to mistake the old format for new-version output.
- **Migration**: handled by step 8a (skills/agentspace-status/SKILL.md + SKILL.zh-CN.md fully replaced).

### [Addition] session entry "recently closed" anchor
- **What**: The first line of `## 会话入口` always outputs the most recently closed iteration: `- 最近关闭: iteration_NNNN — <标题> (<完成日期> 关闭 · 宿主 <SHA>|—)` (the one with the greatest completion date; the host SHA comes from the readme's `> 宿主结束 commit:`); if there are no closed iterations → `  ✓ 无已关闭迭代`.
- **Why**: When there is no in-progress task, what resuming a session needs most is "where we got to last time and where the code is" — title/date/host SHA in one line, replacing the old `latest -> iteration_NNNN` bare link.
- **Migration**: handled by step 8a.

### [Fix] 3 fixes from third-party verification merged (eacbeda content)
- **What**: (1) add/remove_whitelist_entry input normalization — `cd -P` before stripping the project-root prefix, so a /tmp-spelled entry no longer mismatches /private/tmp during normalized matching; (2) status.sh soft-warning section blank line — appended only when warnings are actually produced; (3) doctor [13] whitelisted small-file exemptions changed from issue to `[note]` (legitimate explicit user exemptions no longer keep doctor permanently red).
- **Why**: Usage-path defects found by real third-party verification (agentspace-thirdparty mode conversion) — each has a corresponding regression test (t15 blank-line assertion / t17 /tmp spelling --allow).
- **Migration**: handled by step 8a.

### No structural changes
- No AGENTS.md marker block, module directory, or index table structure changes; no 8b step.
