# AGENTSPACE v0.5.1

Upgrade from v0.5.0. Date: 2026-08-06

## Summary

- **24h risk audit: 8 fixes** (high-confidence, evidence-based): complete-plan `-v` un-escaping (ENVIRON+shield), doctor bare awk guards / `--fix` id normalization / [1] latest FIX gating, handoff consume dual matching, update-version atomic write, new-plan python 3.6 compatibility, produce orphan cleanup, index append atomicity.
- **Isomorphic scan closure**: after the audit, a repo-wide pattern scan caught a 7th `-v` escaping hole (doctor notes_insert_row) and 3 non-atomic `>>` appends, all fixed as well.
- **t16-audit-regressions regression**: permanent guardrails for five audit fixes.
- **Methodology captured**: DEVELOPMENT.md gains "script pattern discipline", six contracts (ENVIRON argument passing/dual matching/atomic writes/guards/FIX gating/gate checklist), to prevent recurrence of the same class of problems.
- **status recent activity rework**: workspace event stream (plan/iteration/notes/handoff, not dependent on commits) + commit summaries (type prefixes mapped to Chinese labels), no longer a bare list of commit names.
- **Release process hardening**: changelog-driven update rehearsal made MUST — any new changelog must be rehearsed and recorded, enforced by verify-release [11].

## Changes

### [Fix] complete-plan.sh index rewriting escape-aware (ENVIRON + \037 shield)
**What**: The plan/index.md status/completion-date/result/link rewriting in `AGENTSPACE/scripts/complete-plan.sh` is isomorphic to close-iteration, but it missed the v0.5.0 fix pattern: `-v r="$RESULT_CELL"` gets un-escaped by awk, and when the result text contains `|` the index row splits (7 columns become 8+, subsequent columns misaligned); doctor reports 0 issues and is completely unaware, and only the status soft warning can catch it. Now changed to: the file is first shielded with sed `\|` → \037, RESULT_CELL is passed via ENVIRON, and sed restores it after rewriting.
**Why**: Audit R1 (high) — the same bug class as the nested workspace iteration_NNNN incident (c955df1) slipping through on the plan side.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/complete-plan.sh` is replaced from assets.
2. **No data migration**: existing corrupted rows (if any) need a one-time user-confirmed repair; t16 guards the path.

### [Fix] doctor.sh: entry-table missing guards + --fix id normalization + [1] latest FIX gating + notes_insert_row ENVIRON
**What**: Four fixes:
- The `todo_ids`/`prog_ids` extraction in [2]/[3] used bare awk with no guard — when plan.md/iterations.md is missing, exit 2 aborts and skips all checks from [3] to [12] (audit R3). Added `2>/dev/null || true`; when missing, the existing per-file warn reports it.
- [2]/[3] orphan row deletion did not normalize ids first — a manually written `| 1 |` row (with file 0001-*.md existing) would be misjudged as an orphan and deleted (audit R4). Now `as_norm_id` runs first, then compgen/directory matching; non-numeric ids are only warned about, not deleted.
- [1] latest symlink repair had no FIX guard — status.sh (v0.5.0) internally calling doctor made a "read-only" command produce writes (audit R7/F1). Now without `--fix` it only reports; repair happens only with `--fix` (consistent with other tier-1 items); the header comment is updated accordingly.
- notes_insert_row's `-v row="$row"` un-escaped as_cell content — when the note subject contains `|`, the row inserted by --fix splits (newly found by the isomorphic scan). Changed to ENVIRON.
**Why**: Audit R3/R4/R7 + isomorphic scan; doctor is the repair tool, and its own crashes/misdeletions affect every workspace.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/doctor.sh` is replaced from assets.
2. **No data migration**: behavior change — broken `iterations/latest` now reports instead of auto-repairing without `--fix` (status.sh's embedded doctor call is now truly read-only).

### [Fix] handoff.sh: consume dual matching + produce orphan cleanup + --keep atomic append + index creation atomicity
**What**: Four fixes:
- `--consume`'s precheck and row deletion matched by name only — when duplicate-name rows appear in the index (manual edits/legacy), the wrong row was deleted: file and row were not the same item, producing dangling+orphan coexistence (audit R5). Now consistent with doctor [10]: name + location dual matching (`c == name && index($0, loc)`), consuming only the row that points to the derived file.
- `--produce` with a missing template made as_fill_template fail and leave a 0-byte orphan file (audit R8). The failure branch now adds `rm -f`.
- `--keep`'s `>>` append changed to tmp+mv atomic write; the `cat >` first creation of index.md likewise.
**Why**: Audit R5/R8; consume's deletion is the module's most dangerous path and must be consistent with doctor [10]'s existing guard.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/handoff.sh` is replaced from assets.
2. **No data migration**.

### [Fix] new-plan.sh python 3.6 compatibility + index append atomicity; new-iteration.sh likewise
**What**: Two fixes:
- `PYTHONUTF8=1` is a Python 3.7+ feature (PEP 540), ignored on 3.6 — combined with the `LC_ALL=C` exported in v0.4.3, on 3.6 systems reading a CJK title from stdin throws UnicodeDecodeError and new-plan.sh aborts entirely (audit R2, a regression self-introduced in this window). Now `PYTHONIOENCODING=utf-8` is also set (recognized by 3.6 too), with the comment updated.
- The `>>` appends to `plan/index.md` / `iterations/index.md` changed to tmp+mv atomic write (audit R8) — a crash window no longer leaves a half-written malformed index row.
**Why**: Audit R2/R8; cross-platform compatibility is a hard user requirement (continuation of bash-ecosystem hardening).
**Migration**:
1. **Scripts (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/new-plan.sh`, `AGENTSPACE/scripts/new-iteration.sh` are replaced from assets.
2. **No data migration**.

### [Fix] update-version.sh atomic write
**What**: In `skills/agentspace-update/scripts/update-version.sh`, the `.agentspace-version.json` write changed from a direct `cat >` to same-directory mktemp + mv atomic write (audit R6). The crash window no longer produces an empty marker — previously an empty file would let doctor [9] pass silently (empty-string grep skips both), while status showed `v?` + drift.
**Why**: Audit R6; the version marker is the anchor of the upgrade chain, and silent loss is the most dangerous.
**Migration**:
1. **Plugin-side (no workspace action)**: ships with the plugin's update flow.

### [Fix] verify-release.sh [8] guards + temp-file cleanup
**What**: `bilingual()`'s awk reads had no guard — a missing SKILL.md under set -e + pipefail aborted bare and leaked /tmp temp files (v0.5.0 widened the scope to the new skill, increasing the exposure surface; audit R8). Now each read failure turns into an explicit `[issue]` + cleanup + counting.
**Why**: Audit R8; the release gate itself must fail closed rather than crash bare.
**Migration**:
1. **Dev-only (no workspace action)**: ships with the repo.

### [Addition] tests: t16-audit-regressions.sh
**What**: `tests/t16-audit-regressions.sh` five regressions: ① complete-plan with a `|` in the result → plan/index.md row intact (NF=10) and doctor green; ② doctor --fix keeps live rows with non-zero-padded ids and still deletes true orphans (0999); ③ doctor [1] latest without --fix only reports, repairs only with --fix; ④ handoff consume with duplicate names dual-matches and consumes only the correct item; ⑤ doctor [7] --fix inserts a note row with a `|` in the subject, escaping intact.
**Why**: Audit fixes need permanent guardrails; each is a reproducible old defect (measured failing before the fix).
**Migration**:
1. **Dev-only (no workspace action)**: ships with the repo.

### [Addition] DEVELOPMENT.md script pattern discipline (methodology)
**What**: `skills/agentspace-update/DEVELOPMENT.md` gains "Script pattern discipline", six contracts: ① as_cell escaped content passed to awk must use ENVIRON (no -v); ② row deletion/matching must use dual conditions (name+location) or normalize ids first; ③ all writes must be atomic (tmp+mv / as_atomic_write); ④ all `$(...)` read paths must have `2>/dev/null || true`; ⑤ read-only commands must have no write paths (writes must be FIX-gated); ⑥ new tools must enter the environment gate.
**Why**: The root cause of the 8 audit items + isomorphic scan is "existing correct patterns were not consistently reused"; methodology contracts + t16 guardrails together prevent recurrence.
**Migration**:
1. **Plugin-side (no workspace action)**: ships with the plugin.

### [Addition] changelog-driven update rehearsal made MUST: rehearse-update.sh + verify [11] gate
**What**: The user rule "changelog-driven update rehearsal becomes a must; any newly added changelog must be rehearsed" landed as three layers:
- `rehearse-update.sh` (dev tool, repo root): builds a sandbox workspace from the previous version's assets (`git archive <old-ref>`) → applies 8a (scripts/templates/.gitignore) + 8c (update-version.sh + architecture.json) per the vX.Y.Z CHANGELOG's Migration instructions → milestone commit → convergence verification (version marker / installedAt preserved / scripts byte-identical to assets / doctor green / status renders) → leaves a record in `versions/vX.Y.Z/rehearsal.md`. When an `AGENTS.md (step 8b` instruction is detected, 8b (AGENTS.md text operations) is recorded as MANUAL in the record, flipped to PASS by the agent after executing it by hand per the changelog.
- `verify-release.sh` adds [11]: if the current version has no `Result: PASS` rehearsal record = [issue] — a new changelog without rehearsal does not get released.
- `DEVELOPMENT.md` adds a "Release pipeline (MUST)" section: fixed gate sequence (version marker → changelog → **rehearsal** → verify → self-test → code review → commit+push → two-stage nested upgrade gate), with variants mounted by content.
**Why**: The rehearsal was previously a one-off manual process for v0.5.1; the user requires it to be fixed as MUST, to be done for every new changelog — the script enforces the mechanical part and the agent performs the analysis part per the changelog.
**Migration**:
1. **Dev-only (no workspace action)**: ships with the repo. This tool has already performed a real rehearsal for v0.5.1 (7e8c097 → 0.5.1, record in rehearsal.md in this directory).

### [Feature] status.sh recent activity rework: workspace event stream + commit summaries (no longer bare commits)
**What**: `/agentspace-status`'s "recent activity" changes from "the latest 10 commit subjects" to "up to 10 dated activity timeline entries", merging the two data streams and taking the top 10 — in reverse date order, and within the same day by each stream's "new→old" stable order (not byte order, so a busy day does not drop the latest activity; across streams on the same day the order = stream emission order); dates are displayed and there is no filtering by date window:
- **Workspace events** (the index tables carry their own date column; no dependency on commits): plan created/completed (failed/abandoned), iteration opened/closed, note added, handoff generated — "activity that is not a commit is still recent activity".
- **Commit summaries**: workspace git commits mapped by type prefix to a Chinese summary label (plan→计划 / iteration→迭代 / notes→笔记 / handoff→交接 / update→升级 / fix→修复 / feat→功能 / docs→文档 / test→测试 / chore→杂项 / refactor→重构 / merge→合并 / release→发布 / revert→回退, unrecognized prefixes fall under "提交"), no longer listing meaningless commit names.
Empty state changed from `(无提交)` to `(无动态)`; section header `(最近 10 条)` → `(最多 10 条)`; all reads guarded, missing files naturally yield an empty stream.
**Why**: User feedback "近期动态仅仅是列举一些 commit 没有意义" — activity should be an activity timeline, and commits should at least summarize what is being done.
**Migration**:
1. **Script (handled by step 8a — no manual work)**: `AGENTSPACE/scripts/status.sh` is replaced from assets.
2. **No data migration**: t01/t15 assertions and the SKILL templates (EN/zh-CN) update the section-header suffix in sync.

### No structural changes
- plan/iterations/notes/utils/tests/data/examples/register/handoff schemas unchanged; no new constants; no AGENTS.md content operations (the t13 replay table needs no extension); all changes are at the script behavior layer (the recent-activity rework only changes status.sh output, no structural change).
