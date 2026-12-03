# AGENTSPACE v1.9.3

Upgrade from v1.9.2. Date: 2026-12-03

## Summary

- Documentation prose pass: the core docs lose history/process residue, compressed semicolon sentences are rewritten as whole sentences, and the code-clean example IP becomes a documentation-range address.
- The active skill bodies (daily `agentspace`, init, init-light, update, doctor, status, exp, better-exp, better-exp-report, base-plan, handoff) receive the same sentence-level review; semicolons that correctly separate list items stay, and no rule, command or path changes.
- The deprecated parallel skill's “every session runs `doctor.sh` at every wrap-up” line becomes “doctor is not a fixed wrap-up step”, matching the explicit-only doctor rule.
- The workspace `AGENTS.md` editions and the `entry-data` / `entry-utils` templates get the same prose pass; step 8a replaces the templates and the sync line updates AGENTS.md. No schema or behavior change.

## Changes

### [Docs] Core documentation sentence-level pass

- **What**: `README.md` and `README.zh-CN.md` rewrite the current-prose semicolon run-ons into separate sentences (intro, core concepts, handoff, commit discipline, version management). `skills/SKILL-TAXONOMY.md` states the deprecated parallel rationale in the present tense and splits its semicolon sentences. `skills/agentspace-update/DEVELOPMENT.md` drops audit-date and version provenance from the current instructions, splits its long rule paragraphs, and keeps the technical contracts intact. The release-history tables and compact table cells keep their list semicolons.
- **Why**: the x-code-clean pass classifies compressed semicolon clauses as residue: two independent thoughts on one line, history narration, and provenance dates. The docs now read as current instructions, not as a record of the editing session.
- **Migration**: plugin-side only; no workspace files change.

### [Fix] Code-clean skill example address

- **What**: the negative example in `skills/agentspace-code-clean/SKILL.md` and its Chinese edition changes from `10.1.2.3:8000` to `192.0.2.10:8000` (RFC 5737 documentation range). The rule text is unchanged.
- **Why**: the `no-secrets` checker flags the private-address example; a documentation-range address demonstrates the placeholder rule without carrying a secret-shaped value.
- **Migration**: plugin-side only.

### [Docs] Procedural skill docs sentence-level review

- **What**: the active skill bodies (both editions) rewrite the semicolon sentences where two policies, a command and its follow-up action, or an instruction and its rationale were compressed into one line — daily `agentspace`, init, init-light, update, doctor, status, exp, better-exp, better-exp-report, base-plan and handoff. The deprecated parallel skill's “every session runs `doctor.sh` at every wrap-up” line now says “doctor is not a fixed wrap-up step”. Semicolons that correctly separate enumerated rule clauses stay. Frontmatter descriptions and the user-provided `中文场景沟通` section are untouched.
- **Why**: these are the docs with the most multi-clause prose; the user asked for a whole-document review rather than a mechanical semicolon replacement. List separators in dense reference prose are not defects.
- **Migration**: plugin-side only.

### [Docs] Workspace AGENTS.md and template prose

- **What**: both workspace `AGENTS.md` editions split the compressed semicolon sentences in the host-repo forms, messages, iteration environment/run-log, exp, env/data/utils and handoff sections, plus the parallel-coordination and code-hygiene rules. The `entry-data` and `entry-utils` templates split their two-sentence lines and use the backticked `utils/` spelling.
- **Why**: the same prose standard applies to the rules a workspace reads most often; the meaning and every command/path stay unchanged.
- **Migration**: step 8a replaces `templates/entry-data.md` and `templates/entry-utils.md`; run the AGENTS.md sync line below.

bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.2/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.9.2/agents-md-light.md"

### [Tests]

- The full regression suite runs unchanged (59 tests); `verify-release` gates the doc budgets, bilingual parity and frontmatter YAML.
