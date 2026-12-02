# AGENTSPACE v1.9.0

Upgrade from v1.8.3. Date: 2026-12-02

## Summary

- The project-root `AGENTS.md` that `/agentspace-init` and `/agentspace-init-light` install now ends with the `中文场景沟通` section: the user's Chinese communication rules and the banned-word list (`### 禁词表`), carried verbatim except the heading levels.
- Both root-AGENTS templates carry the same section; the context budget for each rises from 3072 to 6144 bytes and a regression test pins the section, its position and both init paths.
- The ledger is untouched: an existing workspace's project-root `AGENTS.md` is outside `AGENTSPACE/`, so the update only bumps the version; the changelog gives the manual append path for older workspaces.

## Changes

### [Feature] Chinese communication section in the root agent document

- **What**: `skills/agentspace-init/assets/root-AGENTS.md` and `skills/agentspace-init-light/assets/root-AGENTS.md` gain a final section:

  ```markdown
  ## 中文场景沟通

  以下约束只在和用户交流时生效。
  … (ten rules: conclusion first, explain objects on first mention, natural Chinese,
     explain terms, direct judgment, deliverable-focused writing, self-check, …)

  ### 禁词表

  基线、实弹、记账、门禁、夹具、对齐、冒烟、… (the user's banned-word list)
  ```

  The body is the user's text verbatim; only the heading levels are adapted (`# 中文场景沟通` → `##`, `## 禁词表` → `###`) because the file already has an H1 project title. Both editions carry the identical section, so a light workspace expanded to full does not duplicate or lose it.
- **Why**: the project-root `AGENTS.md` is the first document an agent reads in a user project; communication style belongs there, not in the ledger. The user asked for this text to be the last section of the root agent document for both init editions.
- **Migration**: handled by the normal version bump — no ledger file changes. New workspaces get the section from init. An existing workspace can append the section from `skills/agentspace-init/assets/root-AGENTS.md` to its project-root `AGENTS.md`; the update never rewrites that file (it is outside the ledger and user-owned).

### [Fix] Root-template budget and regression coverage

- **What**: `verify-release [17]` raises both root-template byte budgets from 3072 to 6144 (the filled templates are 5212 and 4754 bytes). New `tests/t58-humanize-section.sh` asserts the section and its banned-word subheading in both assets, that `## 中文场景沟通` is the last `##` section, and that full init and light init both install it at the project root.
- **Why**: the section adds about 2.5 KB; without the budget change the release gate would fail, and without a test the section could drift out of one edition or move away from the file end.
