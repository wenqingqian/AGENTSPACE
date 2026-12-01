# AGENTSPACE v0.6.1

Upgrade from v0.6.0. Date: 2026-08-15

## Summary

commit text quality check: the gate and the post-hoc audit gain a deterministic "title empty/whitespace-only" rule (lib.sh single source); the agentspace-commit semantic layer adds two questions (spec compliance + relevance to the code change), and the doctor audit uses the same rubric. The script side is replaced by 8a, the skills are plugin-side, and there are no structural changes in the workspace.

## Changes

### [Feature] commit-check.sh: empty/whitespace-only title blocked (8a)
- **What**: If the first line of the draft message is empty or whitespace-only → exit 1 block. New lib.sh helper `as_msg_title_blank` (takes the first line; a hit when empty or whitespace-only), shared by commit-check.sh (block) and doctor [15] (warn).
- **Why**: The real incident sample was an experiment run name impersonating a commit (`(6-run driver launch on .42)`) — quality judgment is inherently semantic and belongs to the agent semantic layer; the script layer only adds this one **zero-false-positive** deterministic rule (an empty title is illegal under any circumstance).
- **Migration**: handled by step 8a (whole scripts replacement, lib.sh includes the new function).

### [Feature] doctor [15]: post-hoc warn for empty/whitespace-only titles (8a)
- **What**: Checks the title of every commit in the audit window: empty/whitespace-only → warn (report only, same semantics as existing [15]).
- **Why**: The gate is up-front, [15] is the post-hoc fallback — empty-title commits produced manually or by bypassing the gate must be visible.
- **Migration**: handled by step 8a.

### [Addition] agentspace-commit skill: Commit-text Quality semantic check (plugin side)
- **What**: Adds a "Commit-text Quality" section after Message Rules — a two-question rubric: ① **spec compliance** (quality standard) — the title (first line) must be a one-sentence description of the code change: acceptable such as `add retry to driver launch`; reject uninformative titles (`driver`/`stuff`), experiment/run identifiers (`(6-run driver launch on .42)` — run number/machine address/config tag, which belong in the iteration readme and data/), bodies that explain why without repeating what, ≤72 characters as a soft line; ② **relevance to the diff** — read `git show --stat`/`git diff --cached --stat` first, then judge; the title's subject must fall within the actual changes (title says driver while the diff only touches data cleaning = an experiment name wearing a commit coat). Handling: on a hit → require rewriting the title/body (code untouched) inside the gate and pass the gate again; if the user insists on the original text → respect it but state clearly that it remains visible in the doctor audit window. Type prefixes (feat:/fix:…) recommended, not mandatory.
- **Why**: Real user observation — experiment-name commits appeared in agentspace-managed repositories; the v0.6.0 semantic layer only covered ledger references and had no text-quality dimension.
- **Migration**: plugin-side, no workspace action needed.

### [Addition] agentspace-doctor skill: Phase C Block 2 audit rubric extended (plugin side)
- **What**: The semantic audit of the latest 20 commit messages in registered repositories expands from "ledger variants" to three dimensions: (a) ledger reference variants (`plan_0013`/"迭代 3"/ledger narration in any language) (b) text quality (whether the title is a one-sentence description of the real change, with no experiment/run identifiers/machine addresses/uninformative titles) (c) relevance to the diff (check `git show --stat`). Each violation reports: sha + dimension + concrete suggestion (e.g. a proposed rewritten title). Report only.
- **Why**: The in-gate agent judgment + the post-hoc audit use the same rubric, consistent with the "same source, no drift" structure of commit-check.sh/[15].
- **Migration**: plugin-side, no workspace action needed.
