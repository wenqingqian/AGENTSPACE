# AGENTSPACE v0.6.4

Upgrade from v0.6.3. Date: 2026-09-01

## Summary

- The commit gate's ledger-id ban extends from the message to **added diff lines** (code comments / string literals): the same lib.sh single-source regex, the same leading-zero anchoring (zero false positives); deleted lines / binary / pure renames never match; edit hunks of rename+edit are still scanned (`-M`, diff-filter `ACMRT`)
- doctor [15] post-hoc audit extended to the content class in sync: each commit reports the first hit per class (message / content / empty title — the three classes do not mask each other), with an added-line budget cap (cost bound)
- rubric skill renamed: agentspace-commit → **agentspace-code-clean** (script name `commit-check.sh` unchanged; trigger conditions unchanged — before a commit in a registered repository)
- Release validation: verify-release [4] reverse direction (lib.sh `COMMIT_*` constants must be in architecture) + [12] implemented-literal guard (self-consumption protection)
- Behavior change: path rules enable rename detection (`-M` + `ACMRT`) — a rename into a blocked path (e.g. top-level `wandb/`) is blocked by its new path

## Changes

### [Addition] commit gate content scan (ledger-id ban on added lines)

- **What**: commit-check.sh adds a "staged diff content" section: scans the **added lines** of the staged diff (`git diff --cached -M -U0 --diff-filter=ACMRT`), and a hit on `COMMIT_BAN_PLAN_RE` / `COMMIT_BAN_ITER_RE` (lib.sh single source, via the new shared matcher `as_diff_added_hits`) is a BLOCK (exit 1), reporting `文件:行号` + excerpt (80 characters; at most 5 hits per file + a `+N more` tail note). lib.sh adds constants `COMMIT_EXCERPT_CAP` / `COMMIT_FILE_HITS_CAP` / `COMMIT_AUDIT_LINE_MAX` (already recorded in architecture constants, see the [Schema] block below). The path-rule pass also adopts `-M ACMRT`.
- **Why**: The user-verified leakage vector — an agent wrote ledger ids like `plan:NNNN` into code comments, and the old gate only checked the message, so content went through unimpeded. The same idiom appearing in the message and in the content is the same class of leakage; leading-zero anchoring on content is equally zero-false-positive (a comment "test plan: 3 phases" still passes). Deleted lines are never blocked — removing an old leak is always allowed (fix-forward); binary has no text hunks, and pure renames have no added lines, so neither naturally matches.
- **Migration**: no manual workspace operation — scripts are replaced automatically by update step 8a (handled by step 8a).

### [Addition] doctor [15] content post-hoc audit

- **What**: For each commit in the window (`COMMIT_AUDIT_N` commits), [15] adds a content scan (`git show -M -U0 --diff-filter=ACMRT --format=`, same `as_diff_added_hits`), reporting the first content hit (`文件:行 + 摘录`); it stands alongside message hits and empty titles — **each class reports its first hit, and they do not mask each other**. An added-line budget `COMMIT_AUDIT_LINE_MAX=100000` caps it (oversized patches are truncated with a note). The path-list pass (`git show --name-only`) also adopts `-M ACMRT`.
- **Why**: What the user found was a content leak **already in history** — the gate can only prevent increments, and [15] is the only deterministic post-hoc net (report only, never rewrite history). First-hit-per-class ensures the content side of a mixed-violation commit is not masked by the message side (their disposition paths differ: message = a history-rewrite decision; content = live code can be fixed forward).
- **Migration**: handled by step 8a (doctor.sh replaced).

### [Addition] skill renamed agentspace-commit → agentspace-code-clean

- **What**: `skills/agentspace-commit/` → `skills/agentspace-code-clean/` (SKILL.md + SKILL.zh-CN.md rewritten in sync): adds a Code & Comment Rules section (deterministic-layer explanation + semantic-layer three prohibitions: variant spellings / ledger narration / run identifiers; content that must cite standard ids belongs in `AGENTSPACE/utils/` or iteration `data/`), and a content-violation remediation path (rewrite the comment so it describes the change itself → restage → pass the gate again; never deform the id to slip past the regex). Trigger conditions and the exit-code protocol (0/1/2/3) are unchanged; **the script name `commit-check.sh` is unchanged** — the AGENTS.md hard rule anchors the script path, not the skill name, and the rename is expressive-layer only, with safety checks on the path reference.
- **Why**: The gate's capability grew from "commit text" to "commit hygiene (content + text)", and the name reflects the scope; the description keeps "must trigger before a commit in a registered repository" as its first clause (en/zh bilingual) to prevent routing drift.
- **Migration**: plugin side (the skill directory ships with the plugin), no workspace operation needed. One reference in the workspace AGENTS.md is renamed:
  **AGENTS.md (step 8b — key code repositories section, commit gate line, replace only the skill reference at the end of the sentence)**:
  Replace the whole line
  ```
  - **commit 门(MUST)**: 在登记仓库执行 `git commit` 前, 必须先运行 `scripts/commit-check.sh <仓库> "<message>"` 并通过(exit 0); 未登记仓库(exit 2)先登记后提交。完整规则见 agentspace-commit skill。
  ```
  with
  ```
  - **commit 门(MUST)**: 在登记仓库执行 `git commit` 前, 必须先运行 `scripts/commit-check.sh <仓库> "<message>"` 并通过(exit 0); 未登记仓库(exit 2)先登记后提交。完整规则见 agentspace-code-clean skill。
  ```
  (the only difference is the skill name at the end of the sentence; the gate semantics line and the script path stay untouched.)
  **DO-NOT-TOUCH (historical records, strictly forbidden to rewrite in passing)**: the old name in the v0.6.0 / v0.6.1 lines of the README Release History, the versions/v0.6.0–v0.6.3 archives, and ledger documents (iterations / plan documents) — they record the facts of the time, and the rename is not retroactive.

### [Fix] release validation and self-consumption protection (dev-only, not deployed)

- **What**: verify-release [4] reverse direction (every `COMMIT_*` constant in the assets lib.sh must already be recorded in the latest architecture constants — the original forward direction only checked architecture→lib one way); adds [12] implemented-literal guard (tracked files must not contain implemented standard ledger-id literals; excluding versions/ archives, nested ledgers, .git/.agents/.zcode); [8] mechanism-phrase pair covers the new agentspace-code-clean bilingual pair; t14 switched to a **working-tree snapshot** (the release gate runs before commit, so negatives must target the tree about to be committed) and gains [12] and [4]-reverse negatives; DEVELOPMENT.md discipline #7 (use the `plan:NNNN` placeholder form in prose, construct test fixtures at runtime with `printf %04d`); all existing test fixtures (t06 / t07 / t16 / t18 / t19) de-literalized.
- [4] reverse direction generalized to all lib.sh constants, and the pre-existing gap `WHITELIST_LARGE_BYTES` was recorded (present in lib / missing in architecture, since v0.5.2).
- **Why**: This repository is itself registered and the gate has no bypass valve — implemented literals in fixtures/documentation would let the repo's own gate block every future edit (making development impossible from v0.6.5 on), and doctor [15] would also report them forever; the guard stops this drift at the release gate rather than at the valveless commit site.
- **Migration**: dev-only — no workspace operation.

### [Schema] architecture constants additions

- **What**: constants gains `COMMIT_EXCERPT_CAP="80"` (content-hit excerpt character limit), `COMMIT_FILE_HITS_CAP="5"` (gate: per-file hit listing limit), `COMMIT_AUDIT_LINE_MAX="100000"` ([15]: per-commit added-line budget).
- **Why**: The established contract between script constants and the architecture snapshot (verify-release [4] forward and reverse); the caps are simultaneously the boundedness of output and the audit cost bound.
- **Migration**: handled by step 8c (.agentspace-architecture.json is copied as the new-version snapshot by the update flow).
