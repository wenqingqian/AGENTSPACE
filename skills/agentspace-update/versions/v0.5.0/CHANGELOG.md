# AGENTSPACE v0.5.0

Upgrade from v0.4.1. Date: 2026-08-06

## Summary

- **status workbench**: new command `/agentspace-status` + new skill — hard scripts do the mechanical aggregation (no main-context pollution) + strict output template (fixed verbatim) + the project overview paragraph synthesized by a subagent; a current-state snapshot, with no "next steps" narrative.
- **status.sh rewrite**: project overview (current-state line) / version and environment / progress overview (escape-aware) / in progress / recent activity (latest 10 entries, dates displayed without filtering by date) / soft warnings (entry-file row-shape validation + version drift + uncommitted + doctor) / session entry.
- **`\|` lesson closure**: close-iteration index rewriting and as_row_cell reading are now escape-aware (placeholder method) — titles/results containing an escaped pipe are no longer split out of alignment or truncated (4th/5th/6th recurrence: index rewriting, status progress overview, as_row_cell reading).
- **Documentation contract fixes**: SKILL.zh-CN example counts 8/4 → 9/5, step 9 two-stage verification gate mirrored from EN; architecture.json AGENTS.md module subsections now include data/examples/handoff.
- **dev tooling**: verify-release [1] checks the marketplace dual version fields, [8] bilingual checklist extended to agentspace-status; new-version.sh marketplace dual-field sync fixed.

## Changes

### [Addition] /agentspace-status workbench command + skill
**What**: New command `commands/agentspace-status.md` + new skill `skills/agentspace-status/` (SKILL.md EN + SKILL.zh-CN.md). The command is a thin wrapper: ① run the hard script `AGENTSPACE/scripts/status.sh <插件版本>` (plugin version = bare version number from plugin.json); ② dispatch **exactly one** Explore subagent to synthesize the project paragraph using the fixed prompt embedded in the skill (`PROJECT_SUMMARY=<段落>`, ≤120 characters, failure → —); ③ replace the script output's `- 项目: —` placeholder line with the paragraph; ④ present as-is. The skill mandates in MUST wording: the main agent must never read any AGENTSPACE/*.md throughout (script output + subagent paragraph are the only data sources); the output template is fixed verbatim (section names/order/empty-state placeholders are hardcoded in status.sh); for follow-up interpretation a subagent must be dispatched using the fixed extraction template.
**Why**: Three user constraints — ① no context pollution (MUST: hard-script aggregation, zero reads by the main agent); ② strict template (MUST: identical output format on every run); ③ comprehensive yet concise (MUST: the script traverses all entry files, ≤2 lines of aggregation per file). Workbench positioning = a current-state snapshot; it does not advance progress and has no "next steps" narrative (user explicit).
**Migration**:
1. **Plugin-side (no workspace action)**: ships with the plugin — command + skill.
2. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/status.sh` is replaced from assets.
3. **No data migration**: read-only.

### [Addition] status.sh rewritten as a workbench
**What**: `AGENTSPACE/scripts/status.sh` output now follows a strict template (section names/order/empty-state placeholders fixed): `# AGENTSPACE Status <日期>` → `## 项目总览` (`- 项目: —` placeholder + `- 现状:` one line: workspace version / in-progress plan·iteration counts / notes count / next index / doctor result) → `## 版本与环境` (workspace vs plugin version match/drift, git dirty/ahead-behind/latest commit) → `## 推进总览` (one line per plan: title truncated ≤40 bytes + iteration count/closed count, title taken from plan/index.md) → `## 进行中` (plan.md Todo lines + iterations.md in-progress lines, empty → `✓ 无进行中`) → `## 近期动态 (最近 10 条)` (`git log -10`, dates displayed but not filtered by date, subject truncated ≤60 bytes UTF-8-safe) → `## 软告警 (N)` (① entry-file row-shape validation: each data row of plan.md/plan/index.md/iterations.md/iterations/index.md/notes.md/register.md/utils.md/tests.md/data.md/examples.md/handoff/index.md compared against the header cell count, escape-aware ② version drift ③ git uncommitted ④ doctor issues read-only run, empty → `✓ 无软告警`) → `## 会话入口` (handoff pending list, shape parsing as before). Accepts an optional argument = plugin version number (bare version; a leading v is stripped automatically).
**Why**: The workbench must balance "comprehensive" and "concise" — the script traverses all entry files but produces only 1-2 lines of aggregation per file; row-shape validation lets the workbench directly catch the index.md:16-class corruption found in audits (produced by bare `-F'|'` rewriting) from now on, without waiting for an audit. UTF-8 truncation: bash substrings remain character-semantic under LC_ALL=C; use `head -c` byte slicing + a sed byte class (built with printf, since BSD sed has no \xHH) to strip an incomplete trailing character.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/status.sh` is replaced from assets.
2. **No data migration**: read-only; the section headers/order are the contract (t15 asserts them verbatim).

### [Fix] close-iteration index rewriting + escape-aware as_row_cell reading (`\|` lesson closure)
**What**: Two bare `awk -F'|'` sites are now escape-aware (placeholder method: `\|` is first replaced with \037, then restored after splitting/rewriting):
- `AGENTSPACE/scripts/close-iteration.sh` iterations/index.md status/completion-date/result rewriting: no more misaligned splits when the title or result contains an escaped pipe (previously caused index rows with 9 cells vs 8 columns, "in progress" lingering in the date column, an empty link column — actual damage in nested workspace iteration_NNNN).
- `AGENTSPACE/scripts/lib.sh` as_row_cell: reading a cell containing an escaped pipe is no longer truncated (close-iteration reading TITLE previously left `\\` behind in the most recently completed row); the returned cell stores the original form (no double escaping).
**Why**: Closure of the 4th/5th/6th recurrence of the `\|` lesson — after insert (v0.4.0)/doctor·status parsing (v0.4.1)/--list (v0.4.2), all three paths (index rewriting, progress-overview parsing, row-cell reading) are now escape-aware. Input hygiene (do not pre-escape `\|` in titles; write the raw `|` directly) is pinned by tests/t15.
**Migration**:
1. **Scripts (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/close-iteration.sh`, `AGENTSPACE/scripts/lib.sh`, `AGENTSPACE/scripts/status.sh` are replaced from assets.
2. **No data migration**: existing rows untouched; workspaces with already-corrupted rows need a one-time user-confirmed repair.

### [Fix] SKILL.zh-CN documentation sync: example counts + step 9 two-stage gate
**What**: Two mechanism-level sync fixes in `skills/agentspace-update/SKILL.zh-CN.md`: ① the step 7 update-plan example counts `8 个文件/4 个模板` → `9 个/5 个` (after the v0.4.0 handoff addition the assets are actually 9 .sh + 5 .md, consistent with the EN version's "(9 at v0.4.x)"); ② step 9 changed from the old single-run doctor description to a two-stage verification gate (first `doctor.sh --fix`, then `doctor.sh`; red items other than [0] resolved before commit, post-commit must be all green — mirrors EN step 9, whose v0.4.1 change had previously gone only into the EN version).
**Why**: In Chinese mode the update agent follows zh-CN; missing mechanism-level instructions make it run the old flow; distorted example counts mislead the agent when checking the replacement list.
**Migration**:
1. **Plugin-side (no workspace action)**: ships with the plugin.

### [Fix] architecture.json AGENTS.md module subsections completed
**What**: In `versions/v0.5.0/architecture.json` and the deployment marker `.agentspace-architecture.json`, the `模块: what / when / how` subsections were completed from 6 to 9 items — adding `data —— 公用数据 (data.md + data/)`, `examples —— 实验配置 (examples.md + examples/)`, `handoff —— 一次性会话交接 (handoff/)` (consistent with the actual `### ` subsections in the asset AGENTS.md, ordered as in the file).
**Why**: Audit finding C2 — the manifest listed only 6 items while the asset has 9 subsections; verify-release [6]'s one-way check (listed items must exist) let the gap through; after completion the contract and the implementation match in both directions.
**Migration**:
1. **Plugin-side (no workspace action)**: ships with the plugin; the workspace `.agentspace-architecture.json` snapshot refreshes at the next update (8c).

### [Addition] tests: t15-status-workbench.sh
**What**: `tests/t15-status-workbench.sh` regression: ① strict template assertions (7 section headers verbatim + `- 项目: —` placeholder + date header + all-green baseline `✓ 无软告警`); ② soft-warning negatives (version drift / seeding a bad row triggers `⚠ 形状:` / uncommitted triggers `⚠ git:`, all green again after restore); ③ full-chain `\|` regression (raw pipe in title: new-iteration → as_cell escaped storage → status in-progress displayed in full → after close-iteration closes it, the index row has 8 columns + escaped pipe NF=11 intact, most recently completed row title intact → progress overview escape-aware count `1 迭代 (1 已关)`); ④ final doctor all green.
**Why**: The workbench template and the `\|` fix need permanent guardrails; verbatim assertions on template section headers prevent "output format drift on every run" (user MUST-2).
**Migration**:
1. **Dev-only (no workspace action)**: ships with the repo.

### [Addition] dev tooling: verify-release and new-version hardening
**What**: `verify-release.sh` [1] version-consistency check now also covers the `marketplace.json` top-level field (previously only plugins[0] was checked — top-level drift slipped past the gate); [8] bilingual checklist adds `skills/agentspace-status`. `new-version.sh` scaffolding fix: the marketplace dual fields (top-level + plugins[0]) are updated in sync within the same lambda (previously two separate lambdas lost the top-level field due to later-write overwrite).
**Why**: The v0.5.0 scaffolding self-test caught the marketplace top level not being updated (plugins[0] updated, top level stuck at 0.4.1); the gate now covers both directions to prevent recurrence.
**Migration**:
1. **Dev-only (no workspace action)**: ships with the repo.

### No structural changes
- plan/iterations/notes/utils/tests/data/examples/register/handoff schemas unchanged; no new constants in lib.sh (the 13 constants such as STALE_DAYS unchanged); no AGENTS.md content operations (the t13 replay table needs no extension); no new files added to the workspace structure.
