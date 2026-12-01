# AGENTSPACE v1.2.5

Upgrade from v1.2.4. Date: 2026-09-08

## Summary

- **[Fix] agentspace-code-clean English description too long (1094 chars > host limit of 1024)**: trimmed to 890 chars, removing only details already spelled out in the body; all trigger-critical information is retained (when it activates / the commit-check.sh gate / no commit for unregistered repos / candidates are report-only / batch comment review only on explicit request). The Chinese description (528 chars) is under the limit and untouched.
- **Dev gate extension (dev side only, not shipped with the plugin)**: the `[14]` check in `verify-release.sh` now appends a 1024-character description limit check after the same PyYAML parse, so an over-long skill can no longer be released.
- This version has no structural changes: no module/structure-tree/template/schema changes, no AGENTS.md text operations (no step 8b), no script changes (step 8a has no diff).

## Changes

### [Fix] SKILL.md description trimming (only redundant details removed, zero semantic change)

- **What**: three deletions on the `description` line of `skills/agentspace-code-clean/SKILL.md`, verbatim:
  1. `never enter code-repo commits — not in the message, not in code or comments; the commit text must describe the actual code change (one-line title, no experiment/run identifiers, related to the diff).` changed to `never enter code-repo commits; the commit text must describe the actual code change.`
  2. `wide-net candidates (plan/iteration word adjacent to digits, any separator — \`plan-12\`, \`plan_12\`, \`plan 13\`) — they never block` changed to `wide-net candidates (plan/iteration word adjacent to digits) — they never block`
  3. `A batch comment review (whole-file, multi-subagent, report-only) over the files this session's commits touched exists — it runs ONLY on the user's explicit request` changed to `A batch comment review (report-only) over the files this session's commits touched runs ONLY on the user's explicit request`
  Length 1094 → 890 characters (limit 1024).
- **Why**: the host enforces a 1024-character limit on skill descriptions and refuses to load the skill when it is exceeded; the deleted fragments (verbatim expansions, separator examples, batch-review implementation details) are all fully stated in the skill body, so triggering and execution are unaffected.
- **Migration**: **plugin-side skill text only — this block requires no workspace migration action.** Skill files are not distributed via /agentspace-update (they update with the plugin itself); do not create, edit, or look for any workspace file for this. No step 8a/8b/8c manual action.

### [Fix] structure tree, templates, module list, table schema, AGENTS.md, scripts, constants: no changes

- **What**: this version only trims the one description above; `versions/v1.2.5/architecture.json` differs from v1.2.4 only in the version field.
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.5; leave the workspace as is and report.
