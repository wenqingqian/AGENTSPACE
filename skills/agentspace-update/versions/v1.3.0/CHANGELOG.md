# AGENTSPACE v1.3.0

Upgrade from v1.2.5. Date: 2026-09-08

## Summary

- **New built-in module: exp experiment records (agentspace-exp)**: independently registered experiments (measurement/validation/investigation), orthogonal to plan (why/what) and iteration (changing code) — exp governs "testing code" and may be unrelated to any plan/iteration. **Registration is opt-in only**: the user explicitly asks for agentspace-exp, or the agent proposes once and the user confirms; routine experiments such as correctness verification at development wrap-up are not registered by default. Shape: `exp.md` entry view (Todo/Doing/last 10 completed) + `exp/index.md` full index (11 columns: experiment/status/related plan/related iteration/key commits/config/dates/result) + `exp/{todo,doing,done}/` experiment manuals (exp_NNNN-<slug>.md) + `exp/exp_data/exp_NNNN/` complete experiment records (machine-local, not in git; data/ artifacts of related iterations are copied here).
- **examples exp_spec contract**: the examples module gains a hard rule — every experiment registered via agentspace-exp must write its config into `examples/exp_spec/exp_NNNN/` (pre-created by new-exp.sh); complete-exp refuses to close an empty directory (only .gitkeep); that subtree is indexed by the exp index's config column and is not registered in the examples.md config list table.
- **Three new scripts**: `new-exp.sh` (register: manual + exp_data/exp_spec pre-creation + table row + index + iteration readme back-reference) / `start-exp.sh` (start: todo→doing, row and section migration + link rewriting) / `complete-exp.sh` (close: result-placeholder gate + config gate + commit points/config-name snapshot written to the index; accepts a manual in doing or todo — small experiments may skip start).
- **commit gate extension**: the bookkeeping-id ban gains `exp_0NNN` (new constant COMMIT_BAN_EXP_RE, leading-zero anchored, zero false positives), banned in messages and added lines alike; no exp wide-net candidate layer (a word adjacent to digits has a high false-positive rate, and every false positive consumes an agent adjudication).
- **doctor [16] exp consistency**: manual ↔ exp.md section ↔ index ↔ exp_spec (the machine-local exp_data directory is checked one-way); --fix is reconciliation-style — for section↔directory misalignment migrate the row first, delete the row only when no manual exists; also guards a missing exp/exp_data/ line in .gitignore (a missing line would let the next milestone commit sweep the full experiment artifacts into ledger history). [4]'s link-check list includes the exp tables; [7] notes accepts exp_NNNN as a source.
- **status exp slots**: overview counts (to run/running) + next exp id + in-progress Doing rows + workspace events (experiment registered/completed).
- **Two new skills (bilingual)**: `agentspace-better-exp` (five-axis experiment-design interrogation before registration: scope / baseline comparison / measurement accuracy / data completeness / reproducibility and termination; x-grilling style — every question comes with a recommended answer, facts are checked against the environment rather than asked of the user, and action starts only after consensus is confirmed) and `agentspace-better-exp-report` (report specification: prefer reusing utils / color-blind-safe palette / one series-to-color mapping for all figures / error bars state n; text — Chinese primary with terms retained, no ambiguous single characters `门`/`臂`, completeness over concision, **self-containedness as the core rule**: readers cannot see the agent's memory, every symbol is defined at first appearance, every conclusion carries a figure/table and a data path).
- **close-iteration / complete-plan related reminders**: when closing an iteration, if open experiments reference it, remind to copy data/ into exp_data; when completing a plan, remind that related experiments stay open (exp may outlive the plan).
- The iteration-readme template gains a "related experiments" section (auto-appended by new-exp.sh; for existing readmes the script inserts the section header on demand); milestone-commit trigger points gain exp creation/completion; the root AGENTS.md template (only takes effect for new inits) is synced.
- No breaking changes; the existing plan/iteration flow is untouched.

## Changes

### [Addition] exp module — files and directories
- **What**: new built-in module `exp`. New workspace files: `AGENTSPACE/exp.md` (entry view, maintained by scripts) and `AGENTSPACE/exp/index.md` (full index, maintained by scripts); new directories: `AGENTSPACE/exp/todo/`, `AGENTSPACE/exp/doing/`, `AGENTSPACE/exp/done/` (each holding .gitkeep); `AGENTSPACE/exp/exp_data/` (not in git; new-exp.sh creates exp_NNNN/ subdirectories on demand, so the migration does not need to pre-create them) and `AGENTSPACE/examples/exp_spec/` (new-exp.sh creates exp_NNNN/ subdirectories on demand, so the migration does not need to pre-create them). The 11-column index header: `| ID | 实验 | 状态 | 关联 plan | 关联 iteration | 关键 commits | 配置 | 创建日期 | 完成日期 | 结果 | 链接 |`.
- **Why**: experiments previously could only live parasitically inside an iteration's readme/data — pure measurement/investigation experiments had no home and their data scattered; exp provides an independent registration slot and an authoritative full record. The three directories (todo/doing/done) exist because "running" is the long-lived intermediate state of an experiment, and directory location is the cheapest visible signal.
- **Migration**:
  1. **handled by step 8a** (scripts/templates/.gitignore replaced wholesale from the assets — including the new scripts new-exp.sh / start-exp.sh / complete-exp.sh, the template exp-manual.md, and the `exp/exp_data/` line in .gitignore).
  2. Copy the two new entry files (new files, no merge issues): `skills/agentspace-init/assets/agentspace/exp.md` → `AGENTSPACE/exp.md`; `skills/agentspace-init/assets/agentspace/exp/index.md` → `AGENTSPACE/exp/index.md`.
  3. Create the three directories (each holding .gitkeep):
     ```bash
     mkdir -p AGENTSPACE/exp/todo AGENTSPACE/exp/doing AGENTSPACE/exp/done
     touch AGENTSPACE/exp/todo/.gitkeep AGENTSPACE/exp/doing/.gitkeep AGENTSPACE/exp/done/.gitkeep
     ```

### [Addition] AGENTS.md — exp module section/structure tree/discipline/read rules (8b exact text)
- **What**: five changes to the workspace AGENTS.md: 3 structure-tree lines, the exp subsection of the module section, the exp_spec contract line in the examples subsection, 4 discipline-line rewrites, 1 read-rule rewrite.
- **Why**: the prompt system's entry point — registration/trigger rules (opt-in), the scripts-only boundary, cross-reference ids, and milestone trigger points must all land in AGENTS.md to be reliably seen by every session.
- **AGENTS.md (step 8b — agent action, exact insertion)** (execute verbatim, 12 edits in total):

  1. Structure-tree exp line: find the line `├── data.md + data/    ← 公用数据(训练集/模型权重/软连接; 全部 gitignore)` and insert two lines **before** it:
     ```markdown
     ├── exp.md             ← exp 入口视图 (Todo + Doing + 最近完成 10 条)
     ├── exp/               ← index.md(全量索引) + todo/ + doing/ + done/ + exp_data/exp_NNNN/(完整实验记录, 不入 git)
     ```
  2. Structure-tree examples line: replace the whole line `├── examples.md + examples/ ← 可复用实验配置(YAML/JSON); 与 tests/ 配合(脚本在 tests/, 配置在 examples/)` with:
     ```markdown
     ├── examples.md + examples/ ← 可复用实验配置(YAML/JSON); exp_spec/exp_NNNN/ 为登记实验的专属配置位
     ```
  3. Structure-tree templates line: replace the whole line `├── templates/         ← 文档模板(plan / iteration-readme / module-entry / note / handoff)` with:
     ```markdown
     ├── templates/         ← 文档模板(plan / iteration-readme / exp-manual / module-entry / note / handoff)
     ```
  4. Module section exp subsection: find the heading line `### data —— 公用数据 (data.md + data/)` and insert **before** it (separated by a blank line):
     ```markdown
     ### exp —— 实验记录 (exp.md + exp/)
     - **what**: 独立登记的实验(度量/验证/调研)。分工: plan 管"为什么/做什么", iteration 管"改代码", exp 管"测代码"; exp 可不关联 plan/iteration(纯度量/调研实验), 关联时经索引的 关联 plan / 关联 iteration 列记录(agentspace-exp 即本模块工作流的称谓, 非斜杠命令)
     - **when**: **用户显式要求走 agentspace-exp, 或 agent 在用户提到要做实验时提议并经用户确认**; 开发收尾的正确性验证等常规实验默认不登记(除非用户确认); 登记前的设计对齐走 agentspace-better-exp skill
     - **how**: `scripts/new-exp.sh "标题" [--plan NNNN] [--iteration NNNN]` → 实验配置**必须**写入 `examples/exp_spec/exp_NNNN/`(脚本预创建) → 运行与结果**全量**落 `exp/exp_data/exp_NNNN/`(关联 iteration 的 data/ 产物复制一份至此; 该目录不入 git, 为本机权威记录) → `scripts/start-exp.sh <id>`(开跑, todo→doing; 小实验可省略) → `scripts/complete-exp.sh <id> <done|failed|abandoned> "结果" [--commit "仓库名@sha,..."]`
     - **commits 语义**: exp 记录测试用关键仓库的 commit **点**(repo@sha, 关闭时落定), 与 iteration 的 commit 窗口(起始/结束)互补; 报告与作图走 agentspace-better-exp-report skill
     ```
  5. examples subsection contract line: find the line `- **when/how**: 有可复用的实验参数/配置时放入 examples/ 并在 examples.md 登记; 测试脚本通过路径引用 examples/ 下的配置` and append one line **after** it:
     ```markdown
     - **exp_spec 契约**: 所有经 agentspace-exp 登记的实验, 其配置必须写入 `examples/exp_spec/exp_NNNN/`(由 new-exp.sh 预创建, 关闭时空目录会被 complete-exp.sh 拒绝); 该子树由 exp/index.md 的配置列索引, 不在 examples.md 登记
     ```
  6. notes subsection source (local replacement): in the when/how line of the notes subsection, replace `必须带"来源"(plan:NNNN / iteration_NNNN)` with `必须带"来源"(plan:NNNN / iteration_NNNN / exp_NNNN)`.
  7. Discipline content-document line (whole-line replacement): replace `- 内容文档(plan 文档 / iteration readme / notes / utils / tests)由 agent 直接撰写, 使用 templates/ 模板` with:
     ```markdown
     - 内容文档(plan 文档 / iteration readme / exp 手册 / notes / utils / tests)由 agent 直接撰写, 使用 templates/ 模板
     ```
  8. Discipline scripts-only line: replace the whole line `- **[MUST] scripts-only**: plan.md / iterations.md / plan/index.md / iterations/index.md 与 .agentspace-repos **只能由 scripts/ 改写**, 禁止手工编辑` with:
     ```markdown
     - **[MUST] scripts-only**: plan.md / iterations.md / exp.md / plan/index.md / iterations/index.md / exp/index.md 与 .agentspace-repos **只能由 scripts/ 改写**, 禁止手工编辑
     ```
  9. Discipline confirm-before-create line: replace the whole line `- **[MUST] 创建前确认**: plan / iteration 创建前必须经用户明确确认; 简单改动不建 plan/iteration` with:
     ```markdown
     - **[MUST] 创建前确认**: plan / iteration 创建前必须经用户明确确认; 简单改动不建 plan/iteration。exp 只在用户显式要求走 agentspace-exp、或 agent 提议并经用户确认后创建; 开发收尾的正确性验证等常规实验默认不建 exp(agent 最多提议一次, 用户未确认不登记)
     ```
  10. Discipline cross-reference line: replace the whole line `- 相互引用一律用 id: \`plan:NNNN\` / \`iteration_NNNN\`; 不用路径, 不用 latest(latest 会翻转)` with:
     ```markdown
     - 相互引用一律用 id: `plan:NNNN` / `iteration_NNNN` / `exp_NNNN`; 不用路径, 不用 latest(latest 会翻转)
     ```
  11. Discipline milestone line (local replacement): in that line, replace `iteration 创建/关闭 · 模块注册` with `iteration 创建/关闭 · exp 创建/完成 · 模块注册`.
  12. Read rule 2 (whole-line replacement): replace the whole line `2. 任务相关时读 plan.md; 会话续接时: 有 handoff 先读 \`handoff/index.md\` 选最新并 consume, 否则读 \`iterations/latest/readme.md\` 的"当前状态 · 下一步"` with:
     ```markdown
     2. 任务相关时读 plan.md(有登记实验时读 exp.md); 会话续接时: 有 handoff 先读 `handoff/index.md` 选最新并 consume, 否则读 `iterations/latest/readme.md` 的"当前状态 · 下一步"
     ```

### [Addition] examples.md — exp_spec explanation line (8b exact text)
- **What**: the header description area of `AGENTSPACE/examples.md` gains one line (the config list table structure is unchanged).
- **Why**: examples.md is the entry point of the examples module; the ownership rule of the exp_spec subtree must be visible at the entry.
- **Migration** (step 8b, execute verbatim): in `AGENTSPACE/examples.md`, find the line `> tests/ 放入口脚本(如何跑), examples/ 放配置(用什么参数跑)。` and append **after** it:
  ```markdown
  > exp_spec 子树除外: 所有经 agentspace-exp 登记的实验, 其配置必须写入 `examples/exp_spec/exp_NNNN/`(由 new-exp.sh 预创建); 该子树由 exp/index.md 的配置列索引, 不在本表登记。
  ```

### [Schema] Templates: new exp-manual template + iteration-readme related-experiments section
- **What**: new template `templates/exp-manual.md` (sections: experiment question and scope / hypothesis and expectations / plan and configuration / relations / results / data artifact list / log; the results section contains the placeholder comment `<!-- 一句话结论; 关闭 exp 前必填 -->` = new constant RESULT_PH_EXP); `templates/iteration-readme.md` gains a `## 相关实验` section between "Code changes (diff)" and "Environment" (auto-appended with an id reference by new-exp.sh; existing readmes need no retroactive fill-in, the script inserts the section header on demand).
- **Why**: the alignment output of better-exp needs a deterministic landing place (the question/hypothesis/plan sections correspond to the five axes); the iteration↔exp relation needs a back-reference slot.
- **Migration**: handled by step 8a (templates replaced wholesale). Existing documents need no retroactive fill-in.

### [Addition] agentspace-better-exp skill (the 10th skill)
- **What**: `skills/agentspace-better-exp/SKILL.md` + `SKILL.zh-CN.md`. Content: iron rules (start only after confirmation / each question comes with a recommended answer / facts are checked against the environment / no run without consensus / cover first, then dig deeper) + five-axis interrogation (scope fixed and reasonable · baseline comparison fair, including seeds and variance · measurement accurate, including metric definition/warmup/timing basis/environment noise · data complete, including the summary↔detail chain · reproducibility and termination, including pilot and budget) + output contract (settled into the three manual sections, then registered via new-exp.sh) + boundaries (does not replace plan/iteration; abandoning registration ends the process, and no further proposal is made in the same session).
- **Why**: "experiment results without a fixed scope are meaningless" — rather than discovering at the reporting stage that the measurement basis was wrong, interrogate the five failure modes thoroughly before the run starts; x-grilling's method (a single question + recommended answer + fact/decision separation) has proven effective, and the experiment scenario needs a specialized version.
- **Migration**: plugin-side skill, delivered with the plugin update; **the workspace needs no action**. Triggering: activates only after the user chooses to register an experiment (explicitly asking for agentspace-exp or accepting the proposal); the proposal itself is handled by the main agentspace skill §2.

### [Addition] agentspace-better-exp-report skill (the 11th skill)
- **What**: `skills/agentspace-better-exp-report/SKILL.md` + `SKILL.zh-CN.md`. Content: before writing (prefer reusing utils / read the full record / know the audience) + plotting (appearance: color-blind-friendly default Okabe-Ito, one series-to-color mapping for all figures, axes with units, vector or ≥300dpi; data: classify first, state cleaning rules explicitly and never silently, error bars state n and their semantics, derived metrics traceable; in-figure text: self-contained labels, no bare symbols) + text (Chinese primary with established English terms retained / no ambiguous single characters `门`/`臂` / completeness over concision / **self-containedness as the core rule**) + structure (conclusion first / each figure comes with how to read it / conclusions graded / provenance) + report placement (the full report is saved machine-locally in exp_data, the executive summary is mirrored into the manual's results section as self-contained text, no dead links).
- **Why**: the two major failure modes of reports — unreadable figures (arbitrary colors/no variance/isolated labels) and unintelligible text (the agent's memory is invisible to readers, bare symbols and undefined abbreviations everywhere); training the norm is cheaper than remediating afterwards.
- **Migration**: plugin-side skill, delivered with the plugin update; **the workspace needs no action**.

### [Addition] commit gate exp_NNNN ban + doctor [15] sync
- **What**: new lib.sh constant `COMMIT_BAN_EXP_RE="exp_0[0-9]{3,}"`; the message scan and added-line scan in commit-check.sh (the AS_BAN_RE default and both call sites), the AS_BAN_RE defaults of as_diff_added_hits/as_diff_added_candidates in lib.sh, and doctor [15]'s message audit all include it. No exp candidate layer is added (COMMIT_CANDIDATE is not extended).
- **Why**: exp ids entering code-repo commits are as culpable as plan/iteration ids; the leading-zero anchoring is isomorphic to the two existing bans, with zero false positives.
- **Migration**: handled by step 8a (scripts replaced wholesale).

### [Addition] doctor [16] exp consistency + [4]/[5]/[7] extensions
- **What**: new check [16] (manual ↔ exp.md section ↔ index ↔ exp_spec bidirectional; the exp_data directory one-way; --fix is reconciliation-style: for section↔directory misalignment migrate the row, delete the row when no manual exists; warn when .gitignore is missing the exp/exp_data/ line); [4]'s link-check list gains exp.md/exp/index.md; [5]'s placeholder contract gains RESULT_PH_EXP↔exp-manual.md; [7]/notes source contract accepts exp_NNNN ([8] back-reference discipline is still limited to iteration sources).
- **Why**: the four consistency surfaces (directory location/entry table/full index/config slot) are written across scripts, and interrupted windows need a deterministic check as a backstop; the machine-local exp_data directory is absent in a fresh clone, so a directional check avoids permanent red.
- **Migration**: handled by step 8a (scripts replaced wholesale).

### [Addition] status.sh exp slots + close-iteration/complete-plan related reminders
- **What**: status.sh's project overview gains `exp N 待跑 / M 在跑` counts and the next exp id, the in-progress section gains Doing rows, workspace events gain experiment registration/completion flows, and the soft-warning line-shape check list gains exp.md/exp/index.md; close-iteration.sh, when closing, reminds to copy data/ into exp_data if open experiments reference this iteration; complete-plan.sh, when completing, reminds that related experiments stay open.
- **Why**: experiments are a long-lived state; what is invisible on the dashboard cannot be managed; data copying and independent closing are the two steps most easily missed at the cross-module seam.
- **Migration**: handled by step 8a (scripts replaced wholesale).

### [Addition] main skill (agentspace) §2 experiment workflow
- **What**: `skills/agentspace/SKILL.md` + `SKILL.zh-CN.md` gain a "run experiments → register exp (opt-in registration only)" subsection (one-time-proposal rule / division-of-labor model / three scripts / report points to better-exp-report), and the discipline and milestone lines are synced with the exp files and trigger points; to stay within the line budget (≤120) two redundant lines are deleted (the duplicate scripts-only line and the standalone "Milestone commit." line).
- **Why**: the trigger rule ("the agent proposes once") must live in the main skill — better-exp itself only activates after confirmation, so having it propose would be self-contradictory.
- **Migration**: plugin-side skill, delivered with the plugin update; **the workspace needs no action**.

### [Addition] verify-release gate extension (plugin side)
- **What**: [8]'s bilingual list includes the two new skills (and fills in the previously missed agentspace-handoff); a new mechanism pairing assertion is added (better-exp's "registration requires explicit user confirmation" exists in both languages); [12]'s real-literal guard derivation includes COMMIT_BAN_EXP_RE; [13] is renamed "assets gitignore contracts" and gains an existence assertion for the exp/exp_data/ line. New tests t33 (exp lifecycle)/t34 (doctor [16] + commit gate + status slots).
- **Why**: new surfaces must be covered by gates — [8]'s list is hardcoded, so a missed addition means no bilingual validation; [12]'s derivation is sed-anchored, so a missed constant derivation leaves the guard silently blind; a missing exp_data gitignore line is the only gap that can silently damage the user's data hygiene.
- **Migration**: plugin side, **the workspace needs no action**.

### No-change block
- **[Fix] structure tree/module list/schema compatibility**: the table structures and existing script behavior of plan.md / plan/index.md / iterations.md / iterations/index.md / register.md / notes.md / data.md / tests.md / utils.md / handoff are **unchanged**; .agentspace-repos / .agentspace-whitelist are unchanged; the three-platform manifest structures are unchanged (version numbers only); commands/ gains nothing new (the two new skills are situationally triggered and have no command wrappers). Migration: none — nothing to do.
