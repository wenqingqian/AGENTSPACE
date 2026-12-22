# Extended discipline and format rules

## Templates and allowed shapes

- Write content documents (plan.md, progress.md, optional plan docs, notes, env.md, utils/data entry docs) from shipped `templates/` only. Never invent headings, table columns, status strings, content categories or management policies. Structural checks live in `scripts/plan-check.py` and `doctor.sh`.

## Cross-references and links

- Identify plans and iterations by id (`plan:NNNN` / `iteration_NNNN`) in durable prose. Never link `iterations/latest` or hard-code `plan/todo/...` package paths in durable records (packages move from `todo/` to `done/` on completion). Relative links to fixed locations like `iterations/iteration_NNNN/readme.md` or `rule/<file>.md` are allowed and checked by link validation.
- Commit messages in code repositories never carry realized bookkeeping ids (`plan:NNNN` / `iteration_NNNN` patterns) or narrate ledger process; `commit-check.sh` enforces the message and staged-file rules. Code, comment and commit text follow `agentspace-code-clean`; clean up past code or history only on explicit user request.

## History corrections and milestones

- Correct contradicted facts in non-contract records in place with smallest edit and add `- <date> corrected: <what> (evidence: <path / SHA / document>)` to the document's Log or a `> correction: ...` line. Never hand-edit script-managed index tables (use their scripts, e.g. `revise-iteration.sh`). Never modify user rule entries without explicit confirmation.
- Transition scripts auto-commit their managed paths inside the ledger's own git repository (skipping commit when no changes at those paths; never committing into a parent host repo). Agent-edited milestones (`progress.md` wrap-up, notes, `env.md`, User Rules) are staged and committed by explicit path at the milestone; commit types: `plan`, `iteration`, `notes`, `env`, `data`, `utils`, `register`, `docs`.
- Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) during ordinary user-project work unless running an explicit `/agentspace-update` flow.
