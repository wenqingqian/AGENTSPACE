---
name: agentspace-status
description: "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '/agentspace-status'); never auto-triggered. Render the workspace status workbench."
---

# AGENTSPACE Status Workbench

Only when the user explicitly runs `/agentspace-status`. Never automatic.

The workbench is a current-state snapshot (what the project is, what state it is in). It does NOT push progress and carries no "next step" narrative.

## Flow (MUST)

0. MUST check the workspace script version gate FIRST: read the `version` field of `AGENTSPACE/.agentspace-version.json` and compare with the plugin version (bare version, no `v`, from the plugin repo's `.zcode-plugin/plugin.json`). If the workspace version differs from the plugin version, or the version file is missing, present the status.sh output verbatim prefixed with EXACTLY this line — no subagent synthesis, no replacement steps:
   `⚠ workspace scripts v<workspace> are behind the plugin v<plugin> — the output below is the old format; run /agentspace-update first`
   (Missing version file → `v?`.) If versions match, continue with steps 1–5.
1. MUST run the hard script: `bash AGENTSPACE/scripts/status.sh <plugin-version>`. The script prints every mechanical section, including the soft slots as fixed placeholders: `- Project: —`, `- Recent mainline: —`, and one `  Summary[<sha>]: —` line per listed commit.
2. MUST collect the commit SHA → repo mapping from the script output: every line matching `^  Summary\[([0-9a-f]+)\]: —`, paired with the repo path from the nearest preceding `#### <name> (<path>)` header (single-host fallback output: the host repo path from the Version and environment section's context — locate it via `git -C AGENTSPACE/.. rev-parse --show-toplevel`).
3. MUST spawn exactly ONE Explore subagent with the project-paragraph prompt below, and pass it the SHA list. Consume only its `PROJECT_SUMMARY=`, `RECENT_SUMMARY=` and `COMMIT_SUMMARY_<sha>=` lines. Subagent failure or empty result → keep all placeholders.
4. MUST replace the placeholders in the script output: `- Project: —` → `- Project: <PROJECT_SUMMARY>`; `- Recent mainline: —` → `- Recent mainline: <RECENT_SUMMARY>`; each `  Summary[<sha>]: —` → `  Summary: <COMMIT_SUMMARY_<sha>>` (missing per-SHA result → keep that line's `—`).
5. MUST present the assembled output verbatim — no added sections, no reformatting, no commentary.
6. MUST NOT read any AGENTSPACE/*.md file in the main context during this command (script output + subagent lines are the only sources).
7. Follow-up questions needing workspace content: MUST delegate to an Explore subagent with the extraction prompt below; MUST NOT read workspace files in the main context.

## Output template (verbatim)

```
# AGENTSPACE Status <YYYY-MM-DD>

## Project overview
- Project: <paragraph> / —
- State: <one line from the script>

### Key code repos
- <one line per registered repo: name (path) · branch · dirty N · latest: sha date subject ↑a/↓b> / (no registered repos)

## Version and environment
- <two lines from the script>

## Progress overview
- <one line per plan>

## In progress
- <one line per item> / ✓ none in progress

## Recent activity
### Mainline
- Recent mainline: <2-3 sentence synthesis> / —
### Code commits (key code repos · last 3 per repo) — an empty registry falls back to (host repo · last 5) marked (unregistered …)
#### <repo name> (<path>) — absent in fallback mode, which is the old single-host list
- <sha> · <date> · <subject>
  Changes: <N> files, +A/-D · Linked: <iteration_N · plan:XXXX title> / —
  Summary: <2-3 sentences, analyzed per sha> / —
### Workspace events (last 10)
- <one line per event> / (no activity)
### Ledger (agentspace bookkeeping · last 5)
- <one line per ledger commit> / (no ledger entries)

## Soft alerts (N)
- <one line per alert> / ✓ no soft alerts

## Session entry
- Last closed: <latest closed iteration, if any> / ✓ no closed iterations
- <handoff lines>
```

Section names, order and empty-state placeholders are hard-coded by status.sh — the command side must not modify them.

## Project-paragraph subagent prompt (verbatim; replace <SHA1> <SHA2> … with the collected list)

> Read-only synthesis. Read ONLY these files: AGENTSPACE/AGENTS.md (Project Overview section), AGENTSPACE/plan.md, AGENTSPACE/plan/index.md, AGENTSPACE/iterations.md, AGENTSPACE/iterations/index.md, AGENTSPACE/exp.md, AGENTSPACE/exp/index.md, AGENTSPACE/notes.md. Produce THREE deliverables:
> 1. `PROJECT_SUMMARY=<paragraph>` — ONE paragraph (≤120 words) stating what the project is and its current state.
> 2. `RECENT_SUMMARY=<2-3 sentences>` — what the recent activity (events + commits) means as a whole: what converged, what was reverted, what is pending. Do not enumerate — synthesize.
> 3. For EACH `SHA@REPO` pair in this list: <SHA1>@<REPO1> <SHA2>@<REPO2> — inspect it via `git -C <REPO> show --stat <sha>` and `git -C <REPO> log -1 --format='%s' <sha>`; write `COMMIT_SUMMARY_<sha>=<2-3 sentences>` — what the change does and why, linking to its iteration/plan when the workspace records it. If a SHA cannot be inspected, omit its line.
> Return EXACTLY one line per deliverable as `FIELD=value` (values must not contain newlines). No file excerpts, no lists of facts, no commentary.

## Follow-up extraction subagent prompt (verbatim)

> Read-only extraction. Read the workspace files needed to answer: <user's question>. Return ONLY the requested facts, one per line, as `FIELD=value`. No prose, no file excerpts, no markdown.

## Notes

- The script output is a complete template even without soft content (every soft slot stays `—`).
- Status ≠ progress: never invent "next steps". If the workspace has no active work, say so in the relevant sections.
- Soft slots (Project paragraph, Recent mainline, per-commit Summary) are hard-coded placeholders whose CONTENT is agent-analyzed — the slot is template-fixed, the content is soft. Everything else (events, ledger, stats, linkage, anchors) is mechanical.
- Recent activity is a mechanical activity timeline: workspace events from the index date columns (plan created/completed, iteration opened/closed, exp registered/completed, note added, handoff produced), code commits from the REGISTERED key repos (`.agentspace-repos`, 3 per repo, with per-commit stats and iteration linkage), and the workspace's own ledger commits (type prefix mapped to a readable label — plan:, fix:, iteration: — instead of the bare commit subject). An empty registry falls back to single-host probing with an unregistered marker.
- Version gate: the workspace's scripts are workspace-side assets updated only by /agentspace-update. An old workspace produces old-format output even under a new plugin, and the old script itself cannot warn about drift — the gate is the only place this can be caught.
