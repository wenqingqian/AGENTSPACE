# AGENTSPACE v1.9.4

Upgrade from v1.9.3. Date: 2026-12-04

## Summary

- Both READMEs become list-first: the skill table turns into a definition list, enumerable prose turns into bullets, and the commit-gate blockers and version-management flow become nested lists.
- The Release History drops the wide table. Every version is a list entry, and every change point is one sentence labeled Changed, Added, Removed or Fixed, with no usage instructions.
- The release gate and `t41` follow the new format. No schema, command, path or workspace asset changes.

## Changes

### [Docs] List-first README structure

- **What**: `README.md` and `README.zh-CN.md` are restructured around lists. The 14-skill table becomes a definition list with one bullet per skill and its trigger. The plan-title and handoff rules become bullets. The commit-gate blockers become a nested list (bookkeeping ids, experiment-output signatures, blobs, ledger leakage). The version-management paragraph becomes five bullets (archive, preflight, apply, atomicity, modes).
- **Why**: the semicolon run-ons were compressing enumerable items into prose. A list states each item once, keeps trigger and behavior on one line, and removes the table-cell compression that made the skill descriptions hard to read.
- **Migration**: plugin-side only. No workspace file, schema, command or behavior changes.

### [Docs] Release History rewritten as a list

- **What**: the Release History table is replaced by a list. Each version is a bold entry with a date, and each change point is a single sentence tagged `Changed`, `Added`, `Removed` or `Fixed`. Migration steps and usage instructions are removed from the notes. Every existing version keeps its date and its substantive changes.
- **Why**: the old table packed whole releases into one cell, mixed changed/added/fixed points, and often explained how to apply the change. One sentence per point makes the delta scannable and keeps the history logic explicit.
- **Migration**: plugin-side only.

### [Tests]

- `verify-release [10]` now looks for the `- **vX.Y.Z**` entry instead of a table row, in both READMEs.
- `tests/t41-parallel-deprecation.sh` follows the definition-list and release-list format; its deprecation and v1.7.0 assertions are unchanged in substance.
- The full regression suite runs unchanged (59 tests).
