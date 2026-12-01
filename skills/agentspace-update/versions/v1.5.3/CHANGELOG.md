# AGENTSPACE v1.5.3

Upgrade from v1.5.2. Date: 2026-09-12

## Summary

- **code-clean comment rules hardened**: five review comments from the user become rules — ① comments must be self-consistent with the code **after** the change: no feedback-driven comments, no missing context (the pre-change code, rejected alternatives, and discussions that produced the current change are all missing context; a comment that depends on them is residue); ② the former "four-way classification" single item is split into three MUSTs: delete redundant restatement / trim over-explanation / keep what should be kept; ③ process narrative (date narrative, tool/skill provenance) rises from WARN to MUST; ④ new MUST: no IP addresses, hostnames, or other machine-related identifiers and no secrets (tokens, keys).
- **Commit text and comment rules merged**: the commit-text rules gain a MUST — the comment rules below also govern every line of the commit subject and body; the body is not a side door around the comment rules.
- **description examples removed**: the description in the bilingual code-clean SKILL drops the enumeration of rule details and instead directly requires "read this file before acting; the rules in this file are authoritative" (the trigger semantics and two-level structure are retained).
- **CLEANUP bilingual sync**: ① the recognizable-wording list gains "pre-change references"; the bulk-review dimension line gains machine fingerprints and secrets, and the "SKILL.md four classes" wording is aligned with the new rule shape.
- **Deployed asset AGENTS.md**: the discipline "code hygiene" line gains the machine-identifier/secret ban (one 8b verbatim replacement).
- **Tests**: the t13 replay chain gains the v1.5.3 operation; t35 gains new rule assertions (including a reverse assertion that "WARN process narrative" is gone); verify-release [8] gains one new mechanism phrase pair.
- Plugin-side files (SKILL/CLEANUP/tests) are delivered with the plugin update, with no workspace action; the only manual migration is the **8b** verbatim replacement of the AGENTS.md code-hygiene line; no schema/structure changes.

## Changes

### [Fix] code-clean SKILL bilingual — comment rules hardened and description trimmed
- **What**: `skills/agentspace-code-clean/SKILL.md` + `SKILL.zh-CN.md`: the comment-rules section is reorganized into eight MUSTs — "comments are self-consistent with the current code (no feedback-driven comments/no missing context; the rationale is 'a comment reads as if written specially for the post-change code; pre-change code is missing context')", "delete redundant restatement", "trim over-explanation", "keep what should be kept" (the last three split from the former "four-way classification"; feedback-style explanations fall under the first), "do not reference test instances", "describe code, not conversations" (original text retained), "no process narrative" (formerly WARN, now MUST; date narrative/tool provenance are always forbidden and removed on sight), "no machine fingerprints or secrets" (no IP/hostname/internal topology/port/user path, no token/key/password; use readable placeholder names for slots). The commit-text rules section adds, after the two existing MUSTs, "the comment rules also govern commit text" (with a change-description exemption: the body has the attached diff as present context, so delta statements and migration facts are legitimate). The machine-identifier enumeration of "no machine fingerprints or secrets" is narrowed to host:port bound to a specific machine. The bilingual description drops the rule enumeration and instead says "read this file in full before writing or reviewing; all rules and classifications are authoritative in this file".
- **Why**: The four problem classes identified in user review — using examples instead of a must-read constraint, comment rules not covering commit text, a single classification item that is unenforceable, and the lack of an explicit ban on feedback-driven/missing-context and machine-information leaks; process narrative was already banned in the deployed AGENTS.md summary, and raising the skill itself to MUST removes the two-level gap.
- **Migration**: Plugin-side skill, delivered with the plugin update; **no action is needed in the workspace**.

### [Fix] CLEANUP bilingual aligned with the new rule shape
- **What**: `skills/agentspace-code-clean/CLEANUP.md` + `CLEANUP.zh-CN.md`: the opening parenthesis "comment tiers" changes to "comment rules"; the classification section heading now points to "SKILL.md comment MUSTs"; ① the recognizable-wording list gains "pre-change references ('no longer does X', 'changed from Y to Z')"; the bulk comment review dimension line becomes "whole-comment-level MUSTs (process narrative, machine fingerprints, secrets)" and drops the old reference to SKILL.md's "four-way classification".
- **Why**: CLEANUP is the process half, and its classification and dimension lists mirror the SKILL rule surface verbatim — after the SKILL split and MUST upgrade they must converge in the same round, otherwise bulk review keeps enforcing under the old WARN posture.
- **Migration**: Plugin-side files, delivered with the plugin update; **no action is needed in the workspace**.

### [Fix] Deployed asset AGENTS.md code-hygiene line gains machine-identifier/secret ban
- **What**: In the discipline section's "code hygiene" line of `skills/agentspace-init/assets/agentspace/AGENTS.md`, after "the ban on why-not-alternative feedback residue and test-instance references", the text ", no IP addresses, hostnames, or other machine identifiers, and no secrets (tokens, keys)" is appended; everything else is verbatim unchanged. The root-AGENTS.md template and the bilingual init append block are pointer sentences (no rule enumeration) and need no change.
- **Why**: The deployment summary must align with the skill rule surface in the same round — the new MUST is a genuinely new ban surface, and if the summary does not add it, old workspaces will not see this boundary.
- **Migration**: For the verbatim **8b** replacement of the asset line, see the AGENTS.md block below.

- **AGENTS.md (step 8b — agent action, exact insertion)** (execute verbatim; 1 edit in total; the text matches the canonical asset `skills/agentspace-init/assets/agentspace/AGENTS.md`, which is the source for proofreading):

  1. Discipline-section code-hygiene line (whole-line replacement): replace the entire line `- **[MUST] 代码卫生**: 登记仓库内写入的代码、注释与 commit 文本默认遵循 agentspace-code-clean 被动层规则 — 注释只描述代码意图与约束, 禁止过程叙述(写作日期、所用工具/skill、记账与会话上下文), 禁止 why-not-alternative 反馈残留与测试实例引用; 违规由 commit 门语义层与 code-clean 审查报出, 修复由用户驱动; 既有代码/历史的清理与重建仅在用户显式要求时按该 skill 的 CLEANUP 流程执行` with:
     ```markdown
     - **[MUST] 代码卫生**: 登记仓库内写入的代码、注释与 commit 文本默认遵循 agentspace-code-clean 被动层规则 — 注释只描述代码意图与约束, 禁止过程叙述(写作日期、所用工具/skill、记账与会话上下文), 禁止 why-not-alternative 反馈残留与测试实例引用, 禁止 IP/主机名等机器标识与秘密(token、密钥); 违规由 commit 门语义层与 code-clean 审查报出, 修复由用户驱动; 既有代码/历史的清理与重建仅在用户显式要求时按该 skill 的 CLEANUP 流程执行
     ```

### [Test] t13 replay chain + t35 contract + verify [8] mechanism phrase pair
- **What**: The `tests/t13-upgrade-chain.sh` replay table gains the v1.5.3 operation (the whole-line replacement of the 8b code-hygiene line above, with the old string pinned inline); `tests/t35-code-clean-two-level.sh` gains new rule assertions — the bilingual SKILL files each contain `注释规则同样约束 commit 文本 / apply the Comment Rules below to commit text too` and `无机器指纹与秘密 / carry no machine fingerprints or secrets`, and `WARN 过程叙述 / WARN process-narrative` no longer appears (a reverse assertion pins the upgrade); `verify-release.sh` [8]'s mechanism phrase pair gains `MUST carry no machine fingerprints or secrets|MUST 无机器指纹与秘密`.
- **Why**: New 8b operations must enter the replay chain (a channel regression for old workspaces upgrading version by version); the new MUST and the WARN downgrade are assertable contract surfaces and need to be pinned in both directions.
- **Migration**: Tests are plugin development-side assets; **no action is needed in the workspace**.
