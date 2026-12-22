---
name: agentspace-handoff
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-handoff-produce'); never auto-triggered. Layered 12-30k context checkpoint (default 24k), standalone or AGENTSPACE."
---

# AGENTSPACE Handoff

A handoff is a **layered context checkpoint** for a later session: a structured summary of the session's evolution, decisions, dead ends and state, plus a mechanically extracted **recent transcript window**. It is an external compact — it does not shrink the current session's context; start a new session (or clear) and consume it there.

The core is independent of AGENTSPACE: it runs against `./AGENTSPACE` when that workspace exists, otherwise against `./.handoff`. The workspace is the staging area; the handoff file is portable Markdown.

## 0. User-facing contract

- The user-facing entries are `/agentspace-handoff-produce` and `/agentspace-handoff-consume` (on hosts without commands, invoke the `agentspace-handoff` skill by name).
- Everything the skill does below — the wrapper, the extractor, the lifecycle script, the index — is **internal**. Never ask the user to run a script or copy a command.
- After produce, the user starts a new session and consumes it with `/agentspace-handoff-consume` (or the skill by name); do **not** run the platform's compact.

## 1. Trigger Guard

Proceed ONLY when the user explicitly executes `/agentspace-handoff-produce` or `/agentspace-handoff-consume`, or explicitly requests the `agentspace-handoff` skill's produce/consume flow. Never trigger automatically (not at wrap-up, not at session start). If a handoff is waiting when a session resumes, **offer** to consume it; never consume without the user's go-ahead.

## 2. Produce flow

1. **Pick the root (internal).** Run from the project root. The skill wrapper (`scripts/handoff.sh` next to this skill) defaults to `./AGENTSPACE` when present, otherwise `./.handoff`. Never create a workspace for this.
2. **Update persistent state first (AGENTSPACE mode).** Refresh the active plan's `progress.md` Current state and the in-progress iteration readme's Goal / Code changes, then run `AGENTSPACE/scripts/status.sh` for the snapshot. In standalone mode, capture `git status`, `git log -1` and the relevant environment facts instead.
3. **Name it semantically** — the name is how the next session remembers it. Never `xxx-2`/`xxx-3`; conflicts are refused. Derive it from the session topic; use `session-<timestamp>` only as a last resort.
4. **Produce a draft (internal; the user never types this):**
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --produce --draft \
     --name <name> --description "<one line>" --profile deep
   ```
   The extractor attempts to resolve the latest local session transcript for the current directory and fills `## Session evolution` (timeline scaffold) and `## Recent window`; if no local session is available, it leaves those sections for the agent-authored fallback. To pin a session pass `--session <id>`; for an exported transcript pass `--transcript <jsonl|json|md>`.
   - Profiles: `compact` 12k, `standard` 20k, `deep` 24k (default), `max` 30k. `--budget N` overrides. Use `deep` unless the user asked for another profile.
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
6. **Check before indexing (internal):**
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --check --draft --name <name> --strict
   ```
   Empty sections, a missing `Next steps`, a short recent window or an under-budget deep handoff fail. Short sessions are allowed when the transcript itself is short.
7. **Finalize (internal; re-checks, moves the draft, writes the index row):**
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --finalize --name <name> --description "<one line>"
   ```
   In AGENTSPACE mode, milestone-commit the index row: `git -C AGENTSPACE add -- handoff/index.md && git -C AGENTSPACE commit -m "handoff: <name>"`. In standalone mode the store lives under `.handoff/`; add it to the project's `.gitignore` unless you choose to track its index.
8. **Report only the result.** Tell the user the handoff is ready and that the next session starts with `/agentspace-handoff-consume --name <name>` (or the skill by name); do not paste the file, the script output, or ask them to run anything else.

## 3. Consume flow

The user invokes `/agentspace-handoff-consume` (or the skill by name); the skill runs the list/read/consume steps internally.

1. If the user gave no `--name`: run `--list` and present `name | description | location | time`; ask which one.
2. **Read the file fully**, in this order: `How to resume` → `Objective & constraints` → `Current state` → `Session evolution` → `Next steps`; then `Decisions`, `Dead ends`, `Files & verification`, and `References`. Treat `Recent window` as evidence: search it when a claim needs exact wording, not as a document to recite.
3. **Reconcile with the workspace** before acting: run `status.sh` in AGENTSPACE mode, `git status`/`git log` in standalone; if the handoff and the workspace disagree, the workspace wins and the handoff is stale.
4. After reading (never before — a crash mid-read must not lose the file), remove it internally:
   ```bash
   bash <this-skill-dir>/scripts/handoff.sh --consume --name <name>
   ```
   Default deletes the file and its index row; `--keep` preserves both (debugging/second session), `--archive` moves the file to the store's `archive/` subdirectory (`AGENTSPACE/handoff/archive/` or `.handoff/archive/`) and removes the row.
5. Load referenced `plan:NNNN` / `iteration_NNNN` / notes / files as needed per the workspace reading rules.

## 4. Boundaries

- **External compact**: producing a handoff does not reduce the current context. Use it to start a new session; the checkpoint is the entry there.
- Produce **before** the platform's auto-compact fires — once compact replaces the transcript, the detail is already gone.
- The user-facing entry is always the skill/command; scripts are implementation details.
- Never auto-trigger; never consume without reading first; never rename on conflict.
- In AGENTSPACE mode handoff files, drafts and archives are gitignored, and `handoff/index.md` is committed and scripts-only. In standalone mode the whole store is `.handoff/`, local unless you choose to track its index. Drafts live under `<store>/.drafts/`.
- The handoff is a snapshot, not a source of truth — ledger, code and test results remain authoritative.
- The default 24k budget (12–30k across profiles) is intentional: the recent window is what lets the next session continue without re-reading half the workspace.
