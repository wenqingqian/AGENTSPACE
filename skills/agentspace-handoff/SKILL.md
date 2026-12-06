---
name: agentspace-handoff
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-handoff-produce'); never auto-triggered. Layered 20-30k context checkpoint, standalone or AGENTSPACE."
---

# AGENTSPACE Handoff

A handoff is a **layered context checkpoint** for a later session: a structured summary of the session's evolution, decisions, dead ends and state, plus a mechanically extracted **recent transcript window**. It is an external compact — it does not shrink the current session's context; start a new session (or clear) and consume it there.

The core is independent of AGENTSPACE: it runs against `./AGENTSPACE` when that workspace exists, otherwise against `./.handoff`. The workspace is the staging area; the handoff file is portable Markdown.

## 0. Trigger Guard

Proceed ONLY when the user explicitly executes `/agentspace-handoff-produce` or `/agentspace-handoff-consume`. Never trigger automatically (not at wrap-up, not at session start). If a handoff is waiting when a session resumes, **offer** to consume it; never consume without the user's go-ahead.

## 1. Produce flow

1. **Pick the root.** Run from the project root. The skill wrapper (`scripts/handoff.sh` next to this skill) defaults to `./AGENTSPACE` when present, otherwise `./.handoff`. Never create a workspace for this.
2. **Update persistent state first (AGENTSPACE mode).** Refresh the in-progress iteration readme's Current state · next steps and any open plan docs, then run `AGENTSPACE/scripts/status.sh` for the snapshot. In standalone mode, capture `git status`, `git log -1` and the relevant environment facts instead.
3. **Name it semantically** — the name is how the next session remembers it. Never `xxx-2`/`xxx-3`; conflicts are refused. Derive it from the session topic; use `session-<timestamp>` only as a last resort.
4. **Produce a draft** (not indexed yet):
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --produce --draft \
     --name <name> --description "<one line>" --profile deep
   ```
   The extractor resolves the latest local session transcript for the current directory and fills `## Session evolution` (timeline scaffold) and `## Recent window`. To pin a session pass `--session <id>`; for an exported transcript pass `--transcript <jsonl|json|md>`; with no source, the agent-authored fallback leaves those sections to you.
   - Profiles: `compact` 12k, `standard` 20k, `deep` 24k (default), `max` 30k. `--budget N` overrides.
   - The draft lives in `handoff/.drafts/` and is not listed or indexed.
5. **Fill the curated sections** from the draft and the session record. Read the generated timeline and recent window first; do not rewrite the recent window unless correcting a wrong fact.
   - `How to resume` — read order, first action, what not to repeat.
   - `Project context`, `Objective & constraints`, `Current state` — project/env, user goal and acceptance criteria, branch/HEAD/status, what is running or blocked.
   - `Session evolution` — turn the mechanical timeline into the causal core line: intent → action → observation → decision/state change. Keep user corrections and exact order.
   - `Decisions & rationale` — decision, why, rejected alternatives.
   - `Dead ends / do not retry` — what failed and must not be repeated; write `None` if none.
   - `This session` — what was done, key changes, `data/` artifacts, exact commands.
   - `Next steps` — ordered task list; the first non-comment line is parsed by doctor [11].
   - `Open questions`, `Files & verification`, `References` — pending calls, files/symbols/tests/what is unverified, `plan:NNNN` / `iteration_NNNN` / notes / paths.
   - Preserve exact paths, symbols, commands, error strings, SHAs and identifiers. Aim for ~10k curated tokens beside the ~14k recent window in `deep`.
6. **Check before indexing**:
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --check --draft --name <name> --strict
   ```
   Empty sections, a missing `Next steps`, a short recent window or an under-budget deep handoff fail. Short sessions are allowed when the transcript itself is short.
7. **Finalize** (re-checks, moves the draft, writes the index row):
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --finalize --name <name> --description "<one line>"
   ```
   In AGENTSPACE mode, milestone-commit the index row: `git -C AGENTSPACE add -- handoff/index.md && git -C AGENTSPACE commit -m "handoff: <name>"`. In standalone mode, the file is disposable; add `.handoff/` to the project's `.gitignore` if it is not already ignored.
8. Tell the user the next session starts with `/agentspace-handoff-consume --name <name>`.

## 2. Consume flow

1. If the user gave no `--name`: run `--list` and present `name | description | location | time`; ask which one.
2. **Read the file fully**, in this order: `How to resume` → `Objective & constraints` → `Current state` → `Session evolution` → `Next steps`; then `Decisions`, `Dead ends`, `Files & verification`, and `References`. Treat `Recent window` as evidence: search it when a claim needs exact wording, not as a document to recite.
3. **Reconcile with the workspace** before acting: run `status.sh` in AGENTSPACE mode, `git status`/`git log` in standalone; if the handoff and the workspace disagree, the workspace wins and the handoff is stale.
4. After reading (never before — a crash mid-read must not lose the file), remove it:
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --consume --name <name>
   ```
   Default deletes the file and its index row; `--keep` preserves both (debugging/second session), `--archive` moves the file to `handoff/archive/` and removes the row.
5. Load referenced `plan:NNNN` / `iteration_NNNN` / notes / files as needed per the workspace reading rules.

## 3. Boundaries

- **External compact**: producing a handoff does not reduce the current context. Use it to start a new session; the checkpoint is the entry there.
- Produce **before** the platform's auto-compact fires — once compact replaces the transcript, the detail is already gone.
- Never auto-trigger; never consume without reading first; never rename on conflict.
- Handoff files are disposable and gitignored; `handoff/index.md` is committed and scripts-only. Drafts live in `handoff/.drafts/`.
- The handoff is a snapshot, not a source of truth — ledger, code and test results remain authoritative.
- 20–30k is intentional: the recent window is what lets the next session continue without re-reading half the workspace.
