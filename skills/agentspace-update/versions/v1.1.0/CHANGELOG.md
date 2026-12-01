# AGENTSPACE v1.1.0

Upgrade from v1.0.1. Date: 2026-09-07

## Summary

- **AGENTS.md: user-owned user-rules section + two new MUSTs in the discipline section (user-rule guard / comment hygiene)**: built-in fixed rules and user-distilled working rules are split into two sibling sections — the built-in discipline section stays plugin-owned and can be mechanically compared byte-for-byte against the asset for upgrades; the new user-rules section (`## 用户规则`) is user-owned and updates never rewrite it. Existing workspaces need a one-time split migration (step 8b, exact text operations below), carrying the user-distilled discipline lines into the new section.
- **commit gate: report-only wide-net candidate layer** — lib.sh gains `COMMIT_CANDIDATE_PLAN_RE` / `COMMIT_CANDIDATE_ITER_RE`; commit-check.sh, beyond the ban scan, additionally prints non-blocking CANDIDATES (a plan/iteration word adjacent to digits, any separator). Candidates never change the exit code; the agent's semantic layer adjudicates them one by one.
- **The doctor skill blocks 6/7 (notes content-quality audit, cross-plan conflict audit) and the code-clean batch comment review are plugin-side skill capabilities** — no workspace migration, and no workspace file corresponds to them.
- This version changes no module list, structure tree, template, or table schema.

## Changes

### [Addition] AGENTS.md: user-rules section + two new MUSTs in the discipline section (split migration)

- **What**: `AGENTSPACE/AGENTS.md` changes in exactly three places (all verbatim texts are below): (1) the discipline section gains two MUST lines; (2) the milestone trigger line gains the trigger word `用户规则写入`; (3) a user-owned `## 用户规则` section is appended at the end of the file. Beyond the mechanical insertions, the core migration task of this version is the **split migration**: lines in the workspace's discipline section that are not part of the v1.0.1 built-in set are user-distilled rules; move them verbatim into the new section.
- **Why**: the built-in discipline set must be byte-identical to the asset so that future updates can mechanically diff/upgrade it; user-distilled rules must survive every update verbatim — with both in the same section these two goals cannot be achieved at the same time. Comment hygiene pins the comment-hygiene rule (enforced by the commit gate's semantic-layer process-narration check and the code-clean review) as a MUST; the user-rule guard defines the only way user rules come into being (user-driven; the agent may only make a heuristic proposal when there is evidence of a phenomenon).
- **Migration** (**AGENTS.md (step 8b — agent action, verbatim insertion)**; in conservative mode, present all five steps as the AGENTS.md entry of the step 7 update plan, including any ambiguous lines found in Step 3):

  **Step 0 — idempotence guard**: if `AGENTSPACE/AGENTS.md` already contains the `## 用户规则` heading (it should not exist in a v1.0.1 workspace), skip the section creation in Step 4 and merge the Step 3 migration lines into the existing section.

  **Step 1 — insert the two MUST lines.** Exact position: inside the `## 纪律` section, immediately after the line beginning with `- **[MUST] 脚本报错恢复**:` and before the unprefixed line beginning with `- 内容文档(`. Insert the following two lines verbatim:

  ```markdown
  - **[MUST] 用户规则守护**: 用户规则节的写入/修改/删除只能经用户显式确认; agent 永不自动创建或改写用户规则; agent 提议仅限当前会话内工作或用户指示显现强规则性质时启发式提出(附现象证据), 用户拒绝后同一提议不再重复
  - **[MUST] 注释卫生**: 注释只描述代码意图与约束, 禁止过程叙述(写作日期、所用工具/skill、记账与会话上下文); 违规由 commit 门语义层与 code-clean 审查报出, 修复由用户驱动
  ```

  **Step 2 — milestone trigger line.** Find the unique line beginning with `- **里程碑 git 提交**`. Immediately before `update 应用` insert `用户规则写入 · `, i.e. change the substring `examples/data 登记 · update 应用` to `examples/data 登记 · 用户规则写入 · update 应用`. Do not touch a single character of the rest of the line.

  **Step 3 — split migration (the core of this version).** Construct the v1.0.1 built-in baseline: take the `## 纪律` section of the canonical asset `skills/agentspace-init/assets/agentspace/AGENTS.md` and delete the two MUST lines from Step 1 — what remains is the v1.0.1 built-in set. Compare the workspace `## 纪律` section line by line against this baseline:
  - Every line in the workspace that is not in the baseline (not byte-identical) is a user-distilled rule. Move it verbatim into the new `## 用户规则` section (Step 4), keeping its `[MUST]`/`[SHOULD]`/`[MAY]` marker as is; the migrated lines replace the placeholder comment.
  - Exception: the milestone trigger line is a built-in line, not user content — its only difference from v1.0.1 to v1.1.0 is the insertion of `用户规则写入 · `, which Step 2 already handles. If the difference between this workspace line and the baseline milestone line is only that token, treat it as built-in and do not migrate it.
  - Ambiguous lines (suspected rewrites/rephrasings of built-in lines) must never be migrated automatically: list them one by one in the AGENTS.md entry of the step 7 update plan and let the user decide each — migrate to user rules / keep in discipline / discard.
  - After Steps 1–3 the workspace discipline section must be byte-identical to the asset's discipline section (any remaining difference is either user content awaiting the user's Step 3 decision or an error — recheck).

  **Step 4 — append the new section** at the very end of `AGENTSPACE/AGENTS.md` (after the discipline section, with one blank line before the section), verbatim:

  ```markdown
  ## 用户规则

  > 本节由用户维护: 只记录经用户确认的固定工作规则; 与 纪律(内置规则) 同级, 同样使用 [MUST]/[SHOULD]/[MAY] 分级, 一条一规则。
  > 创建/修改/删除只能由用户驱动; agent 仅可在当前工作显现强规则性质时启发式提议, 经用户确认后写入(见 纪律 节)。

  <!-- 用户规则条目从此处追加 -->
  ```

  When Step 3 finds user-distilled lines, they replace the `<!-- 用户规则条目从此处追加 -->` placeholder line (one rule per line, markers unchanged); if there are no user-distilled lines, the placeholder line stays.

  **BAD migration (what must never be done)**: "add the new user-rules section and sync the discipline section to the latest asset" — no anchor, no verbatim text, no split analysis. Two concrete failure modes: overwrite the workspace discipline section with the built-in set (silently destroying user-distilled rules — data loss), or create an empty user-rules section while the user-distilled rules still linger in the discipline section (the next update's built-in diff will misread them as drift).

### [Addition] commit gate wide-net candidate layer (lib.sh + commit-check.sh)

- **What**: `scripts/lib.sh` gains two readonly constants, recorded verbatim in `versions/v1.1.0/architecture.json`:

  ```
  COMMIT_CANDIDATE_PLAN_RE="(^|[^[:alnum:]_])plan[[:space:]_:-]*[0-9]"
  COMMIT_CANDIDATE_ITER_RE="(^|[^[:alnum:]_])iteration[[:space:]_:-]*[0-9]"
  ```

  `scripts/commit-check.sh` now also prints a report-only CANDIDATES list on the same two surfaces as the ban scan (the whole message draft + the added lines of the staged diff), with a wider net than the standard ban pairs: plan/iteration word + any separator (`- _ :`, space, or none) + digits, e.g. `plan-12`, `plan_12`, "plan 13", `iteration:34`. Lines already hit by the standard ban pairs are never listed as candidates.
- **Why**: the standard ban pairs are deliberately narrow (leading-zero anchored, single separator form) so as to achieve zero false positives, which is why variant spellings escape entirely. The candidate layer fishes those out for explicit adjudication by the agent — candidates never block and never change the exit code (a hard hit is still exit 1); the agent must give a reasoned adjudication for each candidate (allow with a reason, or rewrite).
- **Migration**: handled by step 8a — all `scripts/*.sh` are replaced wholesale by the canonical asset (what actually changes in this version is lib.sh and commit-check.sh; the other ten scripts are byte-identical), `templates/*.md` and `.gitignore` are replaced by the same step and are unchanged in this version. **This block requires no manual workspace operation.**

### [Behavior] doctor blocks 6/7 + code-clean batch comment review (plugin-side capabilities)

- **What**: the doctor skill's `--major` mode gains block 6 (notes content-quality audit: outdated/wrong verdicts + evidence chain, always report-only) and block 7 (cross-plan conflict audit: only plan×plan and plan×knowledge contradictions — duplicates/overlaps explicitly do not count as findings), plus the rule that `--major` must run as the session's only main task. The code-clean skill gains a process-narration comment dimension as a WARN candidate (date narration, tool/skill provenance — agent-adjudicated, never a hard block) and a batch comment review mode (whole-file, multi-subagent, report-only, only on explicit user request, scope = files touched by this session's commits).
- **Why**: audits that require judgment over large volumes of content belong to the agent's semantic layer rather than scripts; positioning them as plugin-side skill capabilities keeps workspace scripts deterministic.
- **Migration**: **plugin-side skill text only — this block requires no workspace migration action.** Blocks 6/7 and the batch review have no corresponding workspace file: do not create, edit, or look for any workspace file for them. (The workspace `scripts/doctor.sh` is unchanged in this version; but like the other scripts it is refreshed by step 8a as usual.)

### [Fix] structure tree, templates, module list, table schema: no changes

- **What**: this version adds no module, removes no module, changes no table column. The `结构` code block in `AGENTSPACE/AGENTS.md` gains no line and loses no line; the five `templates/*.md` and `.gitignore` are identical to v1.0.1; `versions/v1.1.0/architecture.json` differs from v1.0.1 only in the version field, the AGENTS.md section list (new `用户规则`) and the two new constants.
- **Why**: stated explicitly so the update agent does not invent structural work for this version.
- **Migration**: none — nothing to do. If the workspace scan suggests a structure-tree/module/schema change is needed, it is outside v1.1.0; leave the workspace as is and report.
