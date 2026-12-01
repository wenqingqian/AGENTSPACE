# AGENTSPACE v1.2.1

Upgrade from v1.2.0. Date: 2026-09-07

## Summary

- **new-plan.sh slug hard validation**: a plan title must produce a compliant slug — lowercase English words, digits, single hyphens (regex `^[a-z0-9]+(-[a-z0-9]+)*$`); Chinese/uppercase/underscore/punctuation/empty titles are hard-rejected (exit non-zero) **before** any file or table row is written, and the error suggests retrying with a lowercase English title. Applies only to newly created plans — existing plan files, filenames and index rows stay untouched.
- This version has no other changes: no module/structure-tree/template/schema changes, no AGENTS.md text operations (no step 8b).

## Changes

### [Behavior] new-plan.sh: slug hard validation (rejected at the creation entry; existing data untouched)

- **What**: `scripts/new-plan.sh`, after allocating the id and before creating any file or writing any table row, applies the regex `^[a-z0-9]+(-[a-z0-9]+)*$` to the slug derived from the title (lowercase English words + digits + single hyphens; no leading/trailing/consecutive hyphens). Anything non-compliant — containing CJK bytes, uppercase letters, underscores, residual punctuation, or a slug that is empty because the title consists entirely of strippable characters — is hard-rejected via `as_die`, exit non-zero, with an error like:

  ```
  plan slug not allowed: "<slug>" (generated from title "<标题>") — plan filenames
  accept lowercase english words, digits and single hyphens only; retry with a
  lowercase english title (words joined by hyphens)
  ```

  The rejection happens after the id is displayed, but **does not consume a plan id** (no index/entry is written; the next creation reuses the same id).
- **Why**: plan document filenames carry the slug (`plan/todo/NNNN-<slug>.md`). v0.2.2 fixed CJK truncation, but uppercase/underscore/punctuation titles still produced unreadable, hard-to-reference, cross-platform-fragile filenames; rather than cleaning up afterwards, pin the naming contract at the single creation entry and state the compliant form directly in the error, so the agent can retry without guessing.
- **Migration**: **handled by step 8a — all `scripts/*.sh` are replaced wholesale by the canonical asset** (the only script actually changed in this version is `new-plan.sh`). No manual workspace action; the behavior only affects plans created **after** the update — the filenames, documents and index rows of existing plans are not converted in any way, nor are they retroactively validated. If the first `new-plan.sh` after the update uses a Chinese/uppercase/punctuation title it will be hard-rejected: retry with lowercase English words joined by hyphens, e.g. `new-plan.sh "baseline reproduction"`.

### [Fix] structure tree, templates, module list, table schema, AGENTS.md: no changes

- **What**: apart from the `new-plan.sh` slug validation this version has no changes. It adds no module, removes no module, changes no table column; the `结构` code block in `AGENTSPACE/AGENTS.md` gains no line and loses no line; the five `templates/*.md` and `.gitignore` are identical to v1.2.0; `versions/v1.2.1/architecture.json` differs from v1.2.0 only in the version field.
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.1; leave the workspace as is and report.
