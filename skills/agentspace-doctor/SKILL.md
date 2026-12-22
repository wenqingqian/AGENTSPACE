---
name: agentspace-doctor
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-doctor'); never auto-triggered. Deep workspace health check (--minor | --major [--fix])."
---

# AGENTSPACE Doctor Command

Audit an existing AGENTSPACE workspace: deterministic consistency (doctor.sh), per-file content review, and — in major mode — a cross-cutting audit of the whole workspace history against the host repo. Read-only by default; `--fix` enables tiered repairs.

## 0. Trigger Guard

Proceed ONLY when the user explicitly executes `/agentspace-doctor`. Never trigger automatically, and never run as part of wrap-up or any daily rule. The script is a health check, and status and mode may run it as part of their own checks. The skill and any audit are explicit-only. Never run against a project that has no AGENTSPACE workspace (state that plainly and stop).

## 1. Flags and Modes

- `--minor` (default when no flag is given): structure + per-file content review (Phase A + B)
- `--major`: everything in minor, plus the cross-cutting audit (Phase C); minor ⊂ major. It MUST run as the session's sole main task, never in a session that also carries code changes, experiments, or other ledger work. If the current session has work in progress, first suggest running `--major` in a fresh session, and proceed only after the user explicitly insists. `--minor` is unaffected (still fine to run at session wrap-up)
- `--fix`: enable repairs — tier-1 script auto-fixes plus tier-2 confirmed semantic fixes (§5); composes with either mode
- Unknown flags: say so and ask the user; never guess
- No `--force` valve exists and none is provided — the MUST constraints of this skill (report-only audit findings, plan-document immutability, `--major` as a standalone session) have no override flag

## 2. Phase A — Deterministic Core

Run `AGENTSPACE/scripts/doctor.sh [--fix] [--data-links]` first. Its output is the baseline:
- exit 0 → deterministic layer green; exit 1 → red items listed
- Report every deterministic finding verbatim with the [script] source label — do not re-litigate or paraphrase script output. doctor.sh issues are red (hard errors) — never downgrade them to yellow
- The `snapshot:` header (HEAD, dirty-set hash, date) is the audited tree; quote it in the report so two runs are comparable
- [19]-[22] hints (data artifacts, plan lifecycle, notes Status/Current/index consistency, data symlinks) are report-only; carry them into the audit and never upgrade them to red. [0]'s dirty-owner grouping is a hint too — it names the objects to commit, not a separate finding
- `--data-links` is opt-in: the default scan prunes `data/` and `iterations/*/data/`; the flag aggregates absolute data symlinks by area and suggests relative links
- Do not skip this phase in major mode; major layers build on top of it

## 3. Phase B — Minor: Per-File Content Review

**Review scope — read fully**:
- Management tables: `plan.md`, `plan/index.md`, `iterations.md`, `notes.md`, `data.md`, `register.md`
- Environment: `env.md` — read fully; it is the single source of truth. A stale `tests.md` pointer or an empty environment table is a current-state finding
- Entries: `plan/todo/*/plan.md`, `plan/todo/*/progress.md`, `plan/todo/*/content_index.md`, `plan/done/*/plan.md`, `plan/done/*/progress.md`, `plan/done/*/content_index.md`, `iterations/iteration_NNNN/readme.md`, `notes/*.md`, `templates/*.md`
- Handoffs: `handoff/index.md` + `handoff/handoff_*.md` — read the curated sections fully (How to resume through References); read the `Recent window` only when a claim needs exact evidence — it is a mechanical transcript excerpt, not a second summary. The files are gitignored, so git status will not surface them
- If a scoped file is absent (e.g. `data.md` in a workspace that never enabled the on-demand module): note the absence as a blue observation — do not escalate to red/yellow
- Host root `AGENTS.md` — the AGENTSPACE section: internal consistency only (rules and hard rules present and non-contradictory, the Layout section matches the workspace layout). Do NOT diff against plugin-side templates — plugin dev data is off-limits in user projects
- `utils/`, `tests/` — existence/structure correspondence with their entry tables only (e.g. `utils.md` ↔ `utils/`); `scripts/` — correspondence with the architecture contract (`AGENTS.md` Layout section + `.agentspace-architecture.json`), since `scripts/` has no entry table; do NOT prose-review scripts
- `.agentspace-repos` / `.agentspace-whitelist` — script-managed config files (repos.sh / mode.sh only); never prose-review, never hand-edit. Their consistency is doctor.sh [13]/[14]'s job
- `data/` payload: never read
- Plugin dev data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json` etc.): never read (user projects)

**Judgment criterion — current-state assertions vs historical records**:
- Contradiction: two places in the same system claim conflicting current states → **red**
- Current-state assertion contradicted by reality (version marker, index, script behavior) → **red/yellow** (red when clearly provable, yellow when judgment-based). In minor, "reality" = workspace-internal state (tables, indexes, version markers, script outputs) plus directly observable host facts (file presence, git status). Deep host code/git verification belongs to Phase C (major)
- Historical records (closed iterations, completed features, reverted attempts, old-version behavior): **never an issue**; only flag when they mislead without context, and suggest adding context (**yellow**)
- Handoff snapshots are historical records by nature, but one whose References / Next steps no longer matches current state (referenced plan completed, Next steps already done, resume block superseded by `iterations/latest`) misleads a resuming session → **yellow**, with a concrete suggestion: consume it now (read → delete via `/agentspace-handoff-consume`), delete it, or re-produce a fresh snapshot. Never auto-delete or auto-consume — reading the snapshot before consuming is the module contract
- Filler / no-information placeholders → **yellow**
- Optimization opportunities (dedup, distillation gaps, missing context) → **blue** (suggestions only)

Every finding carries a source label — `[script]` (from doctor.sh) or `[agent]` (your judgment) — plus file path and evidence.

## 4. Phase C — Major: Cross-Cutting Audit

Everything in Phase A + B, plus dispatch **parallel subagents** (one per block — the main agent does not do block work itself), then synthesize their reports. If the session has no subagent tooling, run the blocks serially and note the deviation in the report. Subagent instructions MUST include: read-only (never modify the workspace), never read plugin dev data in user projects, report findings with file:line evidence, return a structured list.

- **Block 1 — host code + git outcome verification**: verify outcome claims in iterations/notes and handoff Next steps items ("implemented / fixed / landed / retried push" etc.) against the host code and git log
- **Block 2 — workspace git audit**: workspace repo commit hygiene (milestone-shaped, not fragmented), host start/end commits recorded at close-iteration exist and are on the right branch, pre-update tags sane, `.agentspace-version.json` lastUpdatedAt not stale; PLUS semantic review of recent commit messages (last 20 commit messages, same window as doctor [15]) in the registered key repos (`.agentspace-repos`), three dimensions per the agentspace-code-clean rubric: (a) bookkeeping variants the regexes cannot see — `plan_0013`, "iteration 3", bookkeeping narrative in any language form; (b) commit-text quality — title is a one-line description of the actual change (no experiment/run identifiers like `(6-run driver launch on .42)`, no machine addresses, no information-free titles); (c) relevance — title/body themes land in the actual diff (check `git show --stat`). Report each violation as: sha + dimension + concrete suggestion (e.g. a proposed rewritten title). Report-only.
- **Block 3 — full-history discipline audit**: full-history discipline trace across ALL closed plans/iterations/notes — back-link completeness, `plan:NNNN` / `iteration_NNNN` reference validity, notes sources, index consistency
- **Block 4 — version metadata assertion check**: version/metadata claims in notes/AGENTS.md/readmes vs `.agentspace-version.json` and actual script behavior
- **Block 5 — environment / script call-chain dry run**: for `scripts/` and `utils/` (when enabled) — trace the call chain (source relations, dependencies, template references), judge whether each script can run and whether its intent matches what env.md / plan / iterations claim. Do NOT execute anything
- **Block 6 — notes content-quality review**: scope = the `notes.md` index plus every `notes/*.md` file. Two judgment categories: **outdated** (superseded by facts the workspace has since updated) and **wrong** (falsified by evidence). First read deterministic `python3 AGENTSPACE/scripts/as.py note-check` and `list-notes` output (stale Scope, Topic contention, missing Last verified, broken links), then run note-vs-note cross-review plus notes × plan × commit × iteration cross-validation (evidence-chain checks). Each finding reports: note identifier, judgment category, evidence chain (`plan:NNNN` / `iteration_NNNN` / host commit), and a suggested lifecycle command (`supersede-note` / `retract-note` / `verify-note` — never hard deletion). Report-only forever (§5)
- **Block 7 — cross-plan conflict review** (pre-code review: intercept conflicts at the plan source; NOT a code-quality review): **report conflicts only — duplication / overlap is explicitly not a finding**. Two dimensions: (a) plan-vs-plan contradictions (mutually exclusive goals, scope, or conclusions); (b) plan-vs-knowledge conflicts (a plan's approach contradicts notes conclusions or iteration-verified facts)

Blocks 6 and 7 each get their own subagent, dispatched in parallel with Blocks 1-5 in the same pattern. When the data volume is large, a block may batch internally. The main agent only slices, synthesizes, and presents — never review large volumes of notes or plan full texts in the main context.

**Auto-memory (main agent only)**: subagents do not share your context — cross-check your loaded auto-memory entries against workspace notes (read-only). Contradictory or stale memory entries are reported to the user as yellow; never modify auto-memory.

Synthesize: dedupe findings, merge into the three-tier report, note per-block coverage.

## 5. Repair (--fix)

- **Tier 1 — script layer (automatic)**: run `doctor.sh --fix` — repairs the broken latest symlink, removes orphan table rows (orphan rows only, never completed rows — full history stays in `plan/index.md`), backfills missing notes.md rows for effective-active notes only (never backfills non-active notes). Results are [script] fixes, reported as such
- **Tier 2 — semantic layer (agent, user-confirmed)**: for each red/yellow agent finding, propose a concrete repair (exact file + exact change), get the user's confirmation (per item or as one batch), then execute:
  - Content documents (readmes, notes, examples, templates): edit directly — plan documents are never edited (any mode, any tier; see below)
  - Tables (`plan.md` / `iterations.md` / `plan/index.md` / `iterations/index.md` / `register.md`): scripts only, or the one-time user-confirmed manual exception
- **Optimization (blue)**: list as suggestions; never execute without an explicit user request
- **[14]/[15] findings**: [14] repairs (removing stale registry rows via repos.sh, writing the host shield into .gitignore / .git/info/exclude) are always tier-2 — user-confirmed, never automatic. [15] findings (bookkeeping ids / experiment data already in a code repo's HISTORY) are report-only forever — no tier rewrites git history. Rebuilding (rebase/filter-repo) is the user's decision, and on explicit request it runs per the history-rebuild protocol in agentspace-code-clean's CLEANUP.md
- **Block 6 / Block 7 findings** (notes content-quality judgments, cross-plan conflicts): report-only forever, same level as [15] — no tier auto-repairs them, and doctor must not fix them in place during the run even when the right action gets incidentally confirmed along the way. Their disposition is user-driven: separate work after the report (user-approved fixes run `as.py verify-note` / `supersede-note` / `retract-note`, never delete note files)
- **Plan goals and direction are user-owned — all modes, all tiers**: doctor never modifies the content of a plan package, with or without `--fix`. `plan.md` is always report-only to the agent; a hash mismatch is reported and never repaired. `--fix` may clean only script-managed view rows and index/table shapes. `progress.md` task checkboxes and evidence are agent-maintained; doctor reports structural failures but does not edit them.
- **Historical corrections (v1.8+)**: a `corrected:` line records a discovery-time fix (daily flow, not doctor work). Doctor reports one without an `(evidence: …)` suffix as a hint only, and never blocks on it or edits the record. Script-maintained Summary/Result cells are corrected with `scripts/revise-iteration.sh`. Doctor reports a readme-H1 vs index-Summary mismatch as a hint only. Plan contracts keep their user-owned rule above.
- **Never**: modify in-progress plan/iteration state fields, `data/` payload, host project files (host root AGENTS.md only with explicit user approval), auto-memory

## 6. Report

stdout only — never write report files into the workspace (the workspace repo must stay clean):

```
## /agentspace-doctor <mode> report
### Red (must fix) — N
- [script|agent] <path>: <finding>
### Yellow (warning) — M
### Blue (optimization suggestions) — K
### Conclusion: all green / red N · yellow M · blue K (any red = not green)
```

## 7. Boundaries

- Read-only unless `--fix` is explicitly given
- No workspace file writes, no report files, no auto-memory writes
- `data/` payload never read; plugin dev data never read (user projects)
- Environment claims are verified by static dry-run analysis — never execute the test suite
- the skill is explicit on-demand only; the script has no fixed wrap-up or init step, while status and mode may call it as part of their own checks
