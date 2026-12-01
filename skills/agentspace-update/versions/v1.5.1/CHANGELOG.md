# AGENTSPACE v1.5.1

Upgrade from v1.5.0. Date: 2026-09-11

## Summary

- **Result gate now uses a content criterion**: the "result is filled" gate of close-iteration / complete-plan / complete-exp no longer decides by whether the template comment exists; it now checks for **non-comment content** inside the section — keeping the guidance comment while filling in content is a normal practice, and the old gate treated that as unfilled (the same trap bit six times in testing); a section that is empty apart from comments is still rejected, and the error message names the section and says "comments don't count as content".
- **Milestone commit boundary pinned by scripts**: the seven transition scripts (new-plan / new-iteration / close-iteration / complete-plan / new-exp / start-exp / complete-exp), after the content work is done (the hint line is placed last in the script output — lesson extraction and the like belong to the same milestone as the commit), print `Next [MUST]: ledger-commit now` and **the exact list of paths it just touched** (lib.sh gains `as_commit_hint`; the command pins `git -C <工作区绝对路径>` and carries a suggested `-m` message, pasteable from any cwd — in parallel lanes this is exactly the input for per-path add) — the root cause of the three accident classes (folded commit / reset --soft re-splitting / a missed commit on the creation side) is that "the commit boundary lives only in the agent's memory".
- **Commit gate closes two gaps**: when nothing is staged, the result changes from "no-op PASS" to a precondition error (exit 3, positioned after the message scan — an empty staging area with a forbidden message still reports BLOCKED exit 1; a pure-deletion staging counts as valid staging, so `git rm`-style commits are not caught by mistake); new `--commit` mode: after passing the gate, it **commits the message just verified** with `--cleanup=verbatim` and echoes the stored sha + subject, structurally eliminating the "gate text ≠ commit text" drift (hooks still run as usual; the listed candidate lines are not a block, --commit commits with the candidates, and the decision belongs to the caller).
- **handoff consume reads before destroying**: when consuming, dump the full snapshot to stdout first, then delete the file and the index row (snapshots are not in git; deleting before printing = irrecoverable content loss).
- **Small items**: after new-iteration appends `相关迭代` (Related iterations), it announces "appended + please re-read" (eliminating stale-read Edit conflicts); `as_append_to_section` keeps exactly one blank line between the section-end content and the next heading; close-iteration's status-anomaly error now names the `> 状态:` line it reads from the readme; the note template's `详情` (Details) section declares the doctor [8] backlink requirement in a standalone comment (the requirement previously lived only in doctor's error text); the asset .gitignore gains `iterations/latest` (script runtime state; the contract forbids referencing it, and committing it to git would leave a permanent dirty line).
- **Two behavior adaptations (non-breaking but worth knowing)**: ① the old usage "pass the gate first, then stage" now gets a precondition error instead of PASS — run `git add` first, then pass the gate; ② step ③ of the agentspace-parallel skill's three-part lane self-check (the empty-staging probe) has been synchronized to "add a placeholder file first, then probe".
- No structure/schema changes; scripts/templates/.gitignore are all replaced automatically by step 8a.

## Changes

### [Fix] Result gate: comment-existence criterion → section-content criterion
- **What**: lib.sh gains `as_section_filled <file> <heading>` (strip HTML comments — both multi-line comment regions and inline `<!-- ... -->` spans do not count as content, while any other text does — then decide whether the section has a non-blank content line; headings tolerate trailing whitespace/CR); the three `grep -Fq "$RESULT_PH_*"` substring gates in close-iteration.sh / complete-plan.sh / complete-exp.sh are replaced wholesale by this criterion, and the error message becomes `Results section is empty: <路径> — write the conclusion under '## 结果' (template guidance comments don't count as content)`. The `RESULT_PH_*` constants are kept (they remain the template-drift anchor for doctor [5]), with only the comment updated to "the gate no longer depends on this".
- **Why**: Rejecting a section that has content but keeps the guidance comment, and requiring the comment to be deleted to pass the gate, is a perverse incentive; the gate wants "a conclusion", not "no comments".
- **Migration**: Scripts are replaced automatically by **step 8a**; no action is needed in the workspace.

### [Fix] Milestone commit boundary: transition scripts print the exact commit command
- **What**: lib.sh gains `as_commit_hint <path>...`; the seven transition scripts, after the transition completes, output `Next [MUST]: ledger-commit now` + per-path `git -C AGENTSPACE add <该脚本刚写的路径> && git -C AGENTSPACE commit`. The paths are what the script actually wrote (the three entry sets plan/iterations/exp + indexes + entry files; complete-plan includes the notes path — lesson extraction goes in the same commit as the completion). In parallel lanes the exact paths are precisely the input for per-path add, and do not induce `add -A`.
- **Why**: In a ledger with 24 plans, 4 sessions in testing produced folded commits that needed reset --soft re-splitting; a boundary without script anchoring inevitably relies on memory, and memory is the first thing to fail in multi-plan sessions.
- **Migration**: Scripts are replaced automatically by **step 8a**; no action is needed in the workspace.

### [Fix] Commit gate: empty-staging precondition error + --commit verbatim commit
- **What**: commit-check.sh adds a precondition check after the message scan and staged-content scan but before the verdict: nothing staged and no block → `error: nothing staged ... git add first` (exit 3); nothing staged but the message is already forbidden → still BLOCKED (exit 1, the ban speaks first); a pure deletion (`git rm`) counts as valid staging. New usage `commit-check.sh <repo> --commit "<message>"`: after all scans pass, commit that message with `git commit --cleanup=verbatim` and echo `committed: <sha> <subject>`; when blocked, no commit is produced; the header READ-ONLY declaration becomes "read-only by default, --commit writes explicitly".
- **Why**: Passing the gate before staging yields a meaningless PASS; drift between the gate text and the commit text has no mechanism to catch it (it happened once in testing and was fixed by hand).
- **Migration**: Scripts are replaced automatically by **step 8a**; no action is needed in the workspace.

### [Fix] handoff consume: dump first, destroy after
- **What**: Before deleting the file and index row, the consume action outputs the full snapshot (with the `---- handoff content ----` wrapper line) to stdout; the `--keep` path also dumps first.
- **Why**: Snapshots are not in git, so deleting before printing = irrecoverable loss of the handoff content (in testing one lane could only be reconstructed from the scheduling brief).
- **Migration**: Scripts are replaced automatically by **step 8a**; no action is needed in the workspace.

### [Fix] Append announcement / section-end blank line / status-anomaly error / note backlink hint
- **What**: (1) After new-iteration.sh appends `相关迭代` (Related iterations), it outputs `appended 相关迭代 → <plan 文档路径> (re-read that file before further edits ...)`; (2) lib.sh's `as_append_to_section` keeps exactly one blank line between the section-end content and the next `## ` heading (repeated appends do not produce consecutive blank lines, and no trailing blank line is left when the section ends at EOF); (3) close-iteration.sh's status-anomaly error now names the `> 状态:` line and gives the fix action ("set its status line back to `> 状态: 进行中`"); (4) the `详情` (Details) section of the asset templates/note.md gains a standalone comment: a note distilled from an iteration must link back to that iteration's readme (doctor [8] audit).
- **Why**: 16 consecutive stale-read Edit conflicts after appends; an appended line sitting flush against the next heading violates CommonMark convention; "status anomaly" without saying which line was read causes repeat stumbles; a backlink requirement that lives only in doctor's error text is always deferred.
- **Migration**: Scripts and the note template are replaced automatically by **step 8a**; no action is needed in the workspace; existing notes/ content is not migrated.

### [Fix] Asset .gitignore: iterations/latest kept out of git
- **What**: The asset .gitignore adds an `iterations/latest` line after `iterations/*/data/` (new-iteration.sh flips this symlink on every creation; it is runtime state, the workspace contract forbids referencing latest, and committing it to git would leave a permanent dirty line under the per-path commit discipline).
- **Why**: The hint line gives exact paths; flipping latest should not become noise that is never committed.
- **Migration**: .gitignore is replaced automatically by **step 8a**; no action is needed in the workspace.

### [Fix] agentspace-parallel skill: self-check probe aligned with the empty-staging precondition error
- **What**: Step ③ of the "three-part self-check" in skills/agentspace-parallel/SKILL.md and SKILL.zh-CN.md becomes: first `git add` a placeholder file, then run `commit-check.sh <worktree路径> "自检"` (the gate reports exit 3 as a precondition error for empty staging; that is a process-order problem, not a registration failure).
- **Why**: Under the new empty-staging semantics, the documented probe step executed as written must fail and mislead troubleshooting.
- **Migration**: Plugin-side skill, delivered with the plugin update; **no action is needed in the workspace**.

### [Test] t37 regression + fixture alignment
- **What**: New `tests/t37-gate-criteria-v151.sh` (content criterion for the three gates / inline-comment content line / multi-line-comment empty section / hint text and -m message / exp script hint paths / append announcement and section-end blank line / empty staging exit 3 / pure-deletion staging allowed / --commit both directions and echo / consume dump and --keep / status-anomaly naming); the t12 / t15 fixtures change from "delete the placeholder comment" to "replace it with real content" (under the strict gate, deleting the comment and leaving an empty section = rejection; the two old fixtures exploited exactly the empty-section hole closed by this change).
- **Why**: A behavior change must come with a regression; the old fixtures passing with an empty section is live evidence of the hole.
- **Migration**: Plugin-side tests, delivered with the plugin update; **no action is needed in the workspace**.
