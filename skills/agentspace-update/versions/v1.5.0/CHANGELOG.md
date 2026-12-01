# AGENTSPACE v1.5.0

Upgrade from v1.4.0. Date: 2026-09-10

## Summary

- **base plan**: the plan module gains an immutable direction anchor — located at `plan/base/`, counted separately (ids of the form `base:NNNN`), registered in plan/index.md and in the new Base section of plan.md; the lifecycle `待审核` → `生效` → `被取代`/`废弃` (pending review → active → superseded/retired) is driven by three new scripts, activation pins the first 12 characters of the file's sha256, and doctor [17] audits immutability by reconciliation (a mismatch = corruption; report only, never rewrite automatically).
- **Derivation relationship**: the Todo table and the full index for ordinary plans gain a `基准` (base) column, and `new-plan.sh --base NNNN` declares the owning base; doctor [17] only reports an "open plan linked to a non-`生效` (active) base" — direction disagreements are explicitly left to the user to decide.
- **Review flow and immutability rules built in**: the plan module/discipline/structure tree/milestone lines of the deployed AGENTS.md are rewritten (see Changes for the verbatim migration); the commit-gate ban extends to `base:0NNN` (message and added lines are scanned alike); a 13th skill, agentspace-base-plan (bilingual), holds the creation gate and the review-flow contract "end the session as soon as the draft is written; the user comments on the file".
- **schema migration (8b)**: plan.md and plan/index.md gain columns/sections and `plan/base/` is created (see the Workspace schema block in Changes — without the migration the new scripts misalign, so it must be executed in the same update as 8a).
- **Release gates and tests**: verify-release [8] gains a bilingual mechanism pairing for the base-plan review flow, and [12]'s literal guard now includes the base regex; new t36 lifecycle test; the t13 replay table gains v1.5.0 ops; a v1.4.0 leftover is fixed in passing (the asset AGENTS.md message line lacked the exp enumeration).
- Purely additive capability with no breaking changes; the existing plan/iteration/exp workflows are untouched (complete-plan's index column positions are adjusted internally by the schema migration).

## Changes

### [Addition] base plan component — three scripts + doctor [17] + status integration + commit-gate ban
- **What**: New `scripts/new-base-plan.sh` (produces a `待审核` (pending-review) draft + dual-table registration, and outputs the review-flow MUST prompt), `activate-base-plan.sh` (`待审核` → `生效`, rejects when the direction placeholder is unfilled, pins the first 12 characters of the python3 sha256 into the `校验` (checksum) column of the index row, after which no script writes that file again), `retire-base-plan.sh <id> <replaced|voided> "原因" [--by NNNN]` (`被取代` (superseded) requires the successor to be `生效` (active); the file is never rewritten, and the retired row remains only in the full index). lib.sh gains the `SEC_BASE` / `COMMIT_BAN_BASE_RE` / `BASE_PH_DIR` constants and `as_next_base_id` (separate counting: scans plan/base/ file names + `base:` lines, physically isolated from the ordinary plan counter), `as_slug_of` (single source of truth for slug derivation and hard validation; new-plan/new-exp are brought in line), `as_row_key` (row-matching helper accepts the `base:NNNN` form). doctor gains [17]: bidirectional file↔Base-row reconciliation (orphan rows are deleted by --fix; orphan files are only reported), bidirectional reconciliation of the entry view and the index's open state (--fix rebuilds from the index), checksum reconciliation (mismatch = hard report; --fix does not rewrite either), and derived-link audit (a missing target is always reported; a non-`生效` (active) target is reported only when the derived plan is open). commit gate: `base:0NNN` is added to the hard bans scanned in both messages and added lines (three unions and two human-readable enumerations in commit-check.sh, doctor [15], the as_diff_added_hits/candidates defaults). status.sh: the current-state line gains the base count and next base id, the `进行中` (in-progress) section starts with base rows and appends (base:NNNN) to the end of plan rows, the event stream gains base created/base activated, and the soft warning gains a pending-review draft reminder. Ordinary plans: `new-plan.sh "标题" [--base NNNN[,NNNN...]]` (validates existence, writes the `基准` (base) column, defaults to `-`); complete-plan.sh's index-row update column positions are adjusted for the new schema ($4 status/$7 completion date/$8 result/$9 link).
- **Why**: Under rapid iteration plans get rewritten repeatedly and multiple plans for the same feature run in parallel, so the outcome gradually drifts from the original intent — a class of "immutable after creation" direction anchor is needed as the most fundamental constraint on derived tasks; immutability is made physical by "hash pinning at activation + reconciliation audit", and direction disagreements can only be decided by the user (a new base supersedes the old one; the old file is never rewritten).
- **Migration**: The three scripts and lib.sh/doctor.sh/status.sh/commit-check.sh/new-plan.sh/complete-plan.sh/new-exp.sh are replaced wholesale from the assets by **step 8a**; no manual workspace action is needed; for table structures see the Workspace schema block below.

### [Addition] agentspace-base-plan skill (13th, bilingual)
- **What**: `skills/agentspace-base-plan/SKILL.md` + `SKILL.zh-CN.md` — startup guard, creation gate (user-driven only; it is a direction, not an implementation plan), **review flow (end the session as soon as the draft is written, with the user giving feedback as comments on the file; never self-approve, never activate within the creation session; submit again after revisions)**, the three lifecycle scripts, and the immutability and direction-change rules. The bilingual main agentspace skill gains a pointer subsection after the plan workflow, the `new-plan.sh` line gains `[--base NNNN]`, and the cross-reference line and milestone line are synchronized with base (within the 118/120 line budget; the MUST/SHOULD/MAY tokens are balanced bilingually).
- **Why**: The review flow is the core mechanism of this feature (it does not use the agent plan-mode review) — it deserves a standalone skill carrying the full contract, with the main skill keeping only a pointer.
- **Migration**: Plugin-side skill, delivered with the plugin update; **no action is needed in the workspace**.

### [Fix] Base rules built into AGENTS.md (8b exact text)
- **What**: Ten edits to the asset AGENTS.md: the three structure-tree lines plan.md/plan//templates, the plan module how line and two new bullets (`基准计划` (base plan) and `生命周期` (lifecycle)), a new discipline entry `[MUST] 基准计划不可变`, the cross-reference line gains `base:NNNN`, the milestone line gains the base plan trigger points, and the key-code-repository message line completes the enumeration (fixing a v1.4.0 leftover in passing: that line lacked the exp enumeration). The root-AGENTS.md template hard rules gain one base-plan line; the append block of the bilingual init SKILL.md is synchronized to that line (both take effect only for new inits; an existing project-root AGENTS.md is user content and is not migrated).
- **Why**: Immutability and the review flow are MUST-level discipline; they must live in the workspace entry document and cannot be reachable only through the skill.
- **AGENTS.md (step 8b — agent action, exact insertion)** (execute verbatim; 9 edits in total; the text matches the canonical asset `skills/agentspace-init/assets/agentspace/AGENTS.md`, which is the source for proofreading):

  1. Structure-tree plan.md line (whole-line replacement): replace the entire line `├── plan.md            ← plan 入口视图 (Todo + 最近 Done 10 条)` with:
     ```markdown
     ├── plan.md            ← plan 入口视图 (Todo + 最近 Done 10 条 + Base 基准计划)
     ```
  2. Structure-tree plan/ line (whole-line replacement): replace the entire line `├── plan/              ← index.md(全量索引) + todo/ + done/(含 完成/失败/放弃)` with:
     ```markdown
     ├── plan/              ← index.md(全量索引, 含 Base 节) + todo/ + done/(含 完成/失败/放弃) + base/(基准计划, 激活后不可变)
     ```
  3. Structure-tree templates line (whole-line replacement): replace the entire line `├── templates/         ← 文档模板(plan / iteration-readme / exp-manual / module-entry / note / handoff)` with:
     ```markdown
     ├── templates/         ← 文档模板(plan / base-plan / iteration-readme / exp-manual / module-entry / note / handoff)
     ```
  4. Plan module how line (whole-line replacement): replace the entire line `- **how**: `scripts/new-plan.sh "title"` → 撰写 plan/todo/NNNN-*.md(目标/背景/方案步骤) → `scripts/complete-plan.sh <id> <done|failed|abandoned> "result"`` with:
     ```markdown
     - **how**: `scripts/new-plan.sh "标题" [--base NNNN]` → 撰写 plan/todo/NNNN-*.md(目标/背景/方案步骤) → `scripts/complete-plan.sh <id> <done|failed|abandoned> "结果"`
     ```
  5. plan module gains two bullets (insert after this module's `- **how**:` line, keeping the bullets adjacent):
     ```markdown
     - **基准计划(base plan)**: 方向锚点, 服务于"同一方向出现多个 plan、且最终结果不得漂移"的场景。位置 plan/base/, 单独计数(id 形如 base:NNNN), 登记于 plan/index.md 与 plan.md 的 Base 节; 语义上作为由它派生的一切任务(plan/iteration/exp)的最基础约束, 派生 plan 用 `--base NNNN` 声明归属(索引 基准 列)
     - **base plan 生命周期**: `scripts/new-base-plan.sh "方向标题"`(产出待审核草稿) → 填写方向/约束/边界 → **直接结束会话呈交用户审核**(不走 agent plan 模式审核; 用户在文件上以评论形式反馈, 待审核期间 agent 可按评论修订草稿) → 用户批准后 `scripts/activate-base-plan.sh <id>`(钉定 sha256 校验, 文件自此**物理不可变**, 任何脚本不再写该文件) → 方向变更只能新建 base plan 后 `scripts/retire-base-plan.sh <id> <replaced|voided> "原因" [--by NNNN]`(旧文件永不改写)。生命周期与审核流细则见 agentspace-base-plan skill
     ```
  6. Discipline section gains one line (insert after the `- **[MUST] 创建前确认**: ...` line):
     ```markdown
     - **[MUST] 基准计划不可变**: plan/base/ 下的 base plan 文件激活后严禁修改(激活时校验和已钉定, 改动即损坏, 由 doctor 报出; agent 不得自行改写或"恢复"); 发现 base plan 不可实现或有正确性错误时必须**显式告知用户**, 方向变更(新基准取代/废弃)只能由用户决定; base plan 的创建与修改必须呈交用户审核 — 草稿写好后直接结束会话, 由用户在文件上以评论形式反馈, 激活须待用户明确批准
     ```
  7. Cross-reference line (whole-line replacement): replace the entire line `- 相互引用一律用 id: `plan:NNNN` / `iteration_NNNN` / `exp_NNNN`; 不用路径, 不用 latest(latest 会翻转)` with:
     ```markdown
     - 相互引用一律用 id: `plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN`; 不用路径, 不用 latest(latest 会翻转)
     ```
  8. Milestone line (whole-line replacement): in the line `- **里程碑 git 提交**(具体触发点): plan 创建/完成 · iteration 创建/关闭 · exp 创建/完成 · ...`, replace `plan 创建/完成 · iteration 创建/关闭` with `plan 创建/完成 · base plan 创建/激活/取代/废弃 · iteration 创建/关闭` (leave everything else untouched).
  9. Key-code-repository message line (whole-line replacement): replace the entire line `- **message**: 记账 id(plan:NNNN / iteration_NNNN)与记账叙述永不进入代码仓库 commit; 归属由 iteration readme 的宿主 SHA 记录承担。` with:
     ```markdown
     - **message**: 记账 id(plan:NNNN / base:NNNN / iteration_NNNN / exp_NNNN)与记账叙述永不进入代码仓库 commit; 归属由 iteration readme 的宿主 SHA 记录承担。
     ```

### [Schema] plan.md / plan/index.md table structures and plan/base/ directory (8b — must be executed)
- **What**: two tables gain columns/sections + a new directory. **step 8a does not replace these two files** (they are data files; the asset seed serves only new workspaces), so existing workspaces must migrate verbatim as described below, otherwise the new scripts will misalign their column positions.
- **Workspace schema (step 8b — agent action, exact rebuild)**:

  1. `AGENTSPACE/plan.md` Todo table: replace the header row with `| ID | 计划 | 基准 | 创建日期 | 链接 |`, and the separator row with `| --- | --- | --- | --- | --- |`; in each existing Todo data row, insert ` - ` after the `计划` cell and before `创建日期` (no associated base).
  2. Append to the end of `AGENTSPACE/plan.md` (verbatim):
     ```markdown

     ## Base 基准计划

     > 方向锚点: 待审核 / 生效; 退役(被取代/废弃)只留全量索引。生效后的文件不可变 — 修改即损坏(doctor 报出)。

     | ID | 方向 | 状态 | 创建日期 | 链接 |
     | --- | --- | --- | --- | --- |
     ```
  3. `AGENTSPACE/plan/index.md` default table: replace the header row with `| ID | 计划 | 状态 | 基准 | 创建日期 | 完成日期 | 结果 | 链接 |`, and synchronize the separator row to 8 columns; in each existing data row, insert ` - ` after the `状态` cell and before the `创建日期` cell.
  4. Append to the end of `AGENTSPACE/plan/index.md` (verbatim):
     ```markdown

     ## Base 基准计划

     | ID | 方向 | 状态 | 创建日期 | 审核日期 | 校验 | 备注 | 链接 |
     | --- | --- | --- | --- | --- | --- | --- | --- |
     ```
  5. Create the directory: `mkdir -p AGENTSPACE/plan/base && touch AGENTSPACE/plan/base/.gitkeep`.
  6. The maintenance-script list line in the plan.md header blockquote is synchronized to `由 scripts/ 维护(new-plan.sh / complete-plan.sh / new-base-plan.sh / activate-base-plan.sh / retire-base-plan.sh)` (that line also has a guidance update for `plan/base/ 下`: replace `单个计划内容在 plan/todo|done/ 下, 按需读取。` with `单个计划内容在 plan/todo|done/ 下, 基准计划(base plan)在 plan/base/ 下, 按需读取。`); append one line to the end of the plan/index.md header blockquote: `> 基准计划(base plan)单独计数(id 形如 base:NNNN), 登记在下方 Base 节; 状态: 待审核 / 生效 / 被取代 / 废弃, 校验列为激活时钉定的文件 sha256 前 12 位 — 生效后的 base plan 文件不可变, 校验不符即损坏。` (verbatim identical to the asset seed).
- **Why**: The base column and the Base section are the registration surface for derivation and separate counting; adding columns rather than creating another file keeps the plan module a single entry point.
- **Migration**: The six steps above; when done, `doctor.sh` should be all green ([17] is silent on an empty Base section).

### [Addition] templates/base-plan.md template
- **What**: The new template has four sections, `方向` (Direction)/`约束` (Constraints)/`边界` (Boundaries)/`用户审核记录` (User review record), and its header blockquote declares the immutability contract; the `BASE_PH_DIR` placeholder is the activation gate (activation is refused while the direction is unfilled). The init script's mkdir list gains `plan/base` and its .gitkeep.
- **Why**: A base-plan document has a different shape from an ordinary plan (no status line, no result section — status lives only in the table, and scripts never write the file after creation).
- **Migration**: The template and init script are replaced by **step 8a**; for creating the `plan/base/` directory see Workspace schema step 5.

### [Fix] Release gates and tests — [8]/[12] extension + t36 added + t13 replay ops
- **What**: The `verify-release.sh` [8] mechanism pairing list gains the bilingual pair for skills/agentspace-base-plan: `Immediately end the session` / `直接结束本会话`; [12]'s literal guard LIT_RE extraction now includes `COMMIT_BAN_BASE_RE`. New `tests/t36-base-plan.sh` (lifecycle: draft registration/placeholder and slug rejection/separate counting/activation hash pinning/tamper makes doctor red/retirement and successor validation/--base chaining and illegal rejection/link to a non-active base reported only/orphan rows --fix/entry-view reconciliation); the `tests/t13-upgrade-chain.sh` replay table gains v1.5.0 ops (AGENTS.md ten places + two-table schema rebuild, text read live from the asset); `tests/t18-commit-gate.sh` gains a base: message-ban assertion; t36 is registered in AGENTSPACE/tests.md.
- **Why**: The review flow and the base ban are payload mechanisms — the mechanism pairing prevents bilingual drift, t36 prevents structural regression, and t13 is the second source of truth for the upgrade chain.
- **Migration**: Repository-side development tools only; **no action is needed in the workspace**.

### No-change block
- The files, table structures and script behavior of the iterations/exp/data/examples/utils/tests/notes/register/handoff modules are **untouched** (exp/index.md, iterations/index.md, etc. are unaffected by the `基准` (base) column); the three-platform manifest structure is unchanged (only the version number); the output template shape of skills/agentspace-status is unchanged (the new lines are all data rows within existing sections). This version has step 8a (scripts/templates) + 8b (AGENTS.md ten places + schema six steps) + 8c (marker) complete.
