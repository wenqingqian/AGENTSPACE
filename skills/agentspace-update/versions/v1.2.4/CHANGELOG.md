# AGENTSPACE v1.2.4

Upgrade from v1.2.3. Date: 2026-09-08

## Summary

- **[Fix] three SKILL.md front-matter YAML parse failures (user-confirmed)**: the description is an unquoted YAML scalar containing the `): ` colon+space sequence — colon+space is YAML's mapping indicator, PyYAML reports "mapping values are not allowed in this context", and the skill cannot be loaded on hosts that parse strictly. Fix: in `agentspace-code-clean` one `): ` occurrence in each of the two descriptions becomes `) —` (zero word changes, punctuation only); in the Chinese `agentspace` description one `激活: (1)` becomes `激活 — (1)` (aligning with the em-dash style already used in the English version).
- **Dev gate extension (dev side only, not shipped with the plugin)**: `verify-release.sh` gains `[14] skill/command frontmatter YAML` — every skill/command front-matter block must parse with PyYAML, preventing this class of defect from being released again (t14 gains the corresponding negative case).
- This version has no structural changes: no module/structure-tree/template/schema changes, no AGENTS.md text operations (no step 8b), no script changes (step 8a has no diff).

## Changes

### [Fix] SKILL.md front-matter YAML: three bare-colon rewrites in descriptions (punctuation only, zero word changes)

- **What**: three plugin-side skill files each change one punctuation mark on the `description` line, verbatim:
  1. `skills/agentspace-code-clean/SKILL.md`: ``any separator — `plan-12`, `plan_12`, `plan 13`): they never block;`` changed to ``any separator — `plan-12`, `plan_12`, `plan 13`) — they never block;``
  2. `skills/agentspace-code-clean/SKILL.zh-CN.md`: ``任意分隔符 — `plan-12`、`plan_12`、`plan 13`): 候选永不阻断;`` changed to ``任意分隔符 — `plan-12`、`plan_12`、`plan 13`) — 候选永不阻断;``
  3. `skills/agentspace/SKILL.zh-CN.md`: `仅在两个条件同时满足时激活: (1)` changed to `仅在两个条件同时满足时激活 — (1)` (the English original reads `Activate ONLY when BOTH hold — (1)`, em-dash style; this change aligns the Chinese version with it).
- **Why**: the frontmatter description is an unquoted YAML scalar, and any `冒号+空格` sequence inside a scalar is parsed as a mapping indicator, triggering `mapping values are not allowed in this context` (user-confirmed on the English agentspace-code-clean, line 2 column 812), so the skill cannot load. Rewriting to an em-dash removes the parse ambiguity while staying readable; the quoting option was rejected (quoting all 18 descriptions would be a large change surface, and gate [14] can already stop any future bare colon before release).
- **Migration**: **plugin-side skill text only — this block requires no workspace migration action.** Skill files are not distributed via /agentspace-update (they update with the plugin itself); do not create, edit, or look for any workspace file for this. No step 8a/8b/8c manual action.

### [Fix] structure tree, templates, module list, table schema, AGENTS.md, scripts, constants: no changes

- **What**: apart from the three skill-description punctuation changes above and two dev-side tools (`verify-release.sh` gains the [14] check, `tests/t14-verify-release-negative.sh` gains the [14] negative case) this version has no changes; dev-side tools are not shipped with the plugin and do not enter the version-archive contract surface. `versions/v1.2.4/architecture.json` differs from v1.2.3 only in the version field.
- **Why**: stated explicitly so the update agent does not invent structural work for this version, or invent 8b text operations for AGENTS.md.
- **Migration**: none — nothing to do. This version **has no step 8b**: do not change a single line of `AGENTSPACE/AGENTS.md`. If the workspace scan suggests a structure-tree/module/schema/AGENTS.md change is needed, it is outside v1.2.4; leave the workspace as is and report.
