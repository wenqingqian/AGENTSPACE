# AGENTSPACE v1.7.4

Upgrade from v1.7.3. Date: 2026-12-01

## Summary

- The shipped surface is English-only: workspace scripts (comments, output, error messages, commit hints), templates, entry views and index tables, the English skills and commands, README and DEVELOPMENT. Every `.zh-CN` file stays the Chinese edition; user-written workspace content is never translated.
- The structural schema is English too: section headings, table columns, status words and placeholder comments are now data contracts in English (`## Result`, `## Current state · next steps`, `Status: in progress`, `Done (last 10)` …), and an existing workspace migrates them with one idempotent verb, `rename-schema`, under a permanent old → new mapping table.
- `plan/base/` files stay immutable and keep their old wording; the mapping table is the permanent explanation. Reference integrity is verified after the migration (`retired_refs: 0`, zero new broken links).
- `.gitignore` keeps its two regions: the managed region now ends at an English marker, and `replace` recognises the previous Chinese marker, preserves the user region verbatim and writes the new marker.

## Changes

### [Breaking] Structural schema renamed to English

- **What**: `lib.sh` constants (`SEC_*`, `STATUS_*`, `RESULT_PH_*`, `RESUME_PH_*`) and every script that writes or parses a ledger table now use English section headings, column headers, status values and placeholder comments. The affected contracts: view tables (`plan.md`, `iterations.md`, `exp.md`, `plan/index.md`, `iterations/index.md`, `exp/index.md`), the module registry (`register.md`), `env.md`, `notes.md`, `handoff/index.md`, and the headings scripts read in user documents (`## Result`, `## Environment`, `## Next steps`, `## Related experiments`, `## Code changes (diff)`, `## Rounds`, `## Data artifacts`, `## Log`). The `.gitignore` region marker becomes `# ---- agentspace user region (copied verbatim on update) ----`.
- **Why**: the plugin shipped English prose around Chinese structural names, so an English document could not be written or read without mixing scripts; the names are the last place where a language choice leaked into the data contract.
- **Migration**:
  1. (handled by step 8a) `scripts/`, `templates/` and `.gitignore` are replaced from the assets: the scripts carry the English constants and messages, the templates carry the English headings/columns, and the new `.gitignore` managed region ends at the English user-region marker. `replace` recognises the previous Chinese marker, keeps every line after it byte-identical and writes the new marker — the user region survives.
  2. **AGENTS.md**: synced from the asset (the module table now names `Run log`, `Environment`, `Links`, `Source` and `Details` instead of the old Chinese headings; the rules themselves are unchanged, so no workspace-owned line moves):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.3/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.3/agents-md-light.md"
```

  3. **Existing ledger documents** — one mechanical, idempotent verb renames the structural strings in the workspace's markdown (views, `plan/todo|done/`, `iterations/iteration_*/readme.md`, `exp/`, `notes/`, `handoff/`, `register.md`); `scripts/` and `plan/base/` are never touched:

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" rename-schema
```

     It rewrites exact `## <old>` headings, the table header rows above, `| <status> |` cells, `> 状态: …` status lines to `> Status: …`, the placeholder comments the scripts look for, and the exact guidance comment lines the old templates shipped (they become the current English asset's text; a workspace's own comment text is never touched, and a dated `Log` line `- <date> 创建` becomes `created`). A second run answers `nothing`; a workspace already on the English schema is a no-op. User-written prose, values and free-text cells are untouched. `plan/base/` is skipped by design (active files are immutable): a base-plan draft created before v1.7.4 keeps its old headings; re-create it from the new template, or rename its headings by hand with the user's consent before activating it.
  4. **Reference integrity**: old structural markers are listed on the `Retired paths:` line below and fed to the update verifier; `plan/base/` occurrences are reported as immutable, everything else must reach zero.

     | Old name | New name |
     | --- | --- |
     | `## 结果` | `## Result` |
     | `## 环境` | `## Environment` |
     | `## 下一步` | `## Next steps` |
     | `## 当前状态 · 下一步` | `## Current state · next steps` |
     | `## 当前状态` | `## Current state` |
     | `## 改动面声明` | `## Change surface` |
     | `## 用户审核记录` | `## User review record` |
     | `## 相关实验` | `## Related experiments` |
     | `## 代码变更 (diff)` | `## Code changes (diff)` |
     | `## 运行记录` | `## Run log` |
     | `## data 产物清单` | `## Data artifacts` |
     | `## 日志` | `## Log` |
     | `## 进行中` | `## In progress` |
     | `## 最近完成 (10 条)` | `## Recently done (last 10)` |
     | `## Done (最近 10 条)` | `## Done (last 10)` |
     | `## Base 基准计划` | `## Base plans` |
     | `## 已注册模块` | `## Registered modules` |
     | `## 实验环境` | `## Experiment environment` |
     | `## 数据清单` / `## 工具清单` | `## Data inventory` / `## Tool inventory` |
     | `## 轮次` / `## 关联` | `## Rounds` / `## Links` |
     | `## 目标` / `## 背景` / `## 方案与步骤` | `## Goal` / `## Background` / `## Approach and steps` |
     | `## 方向` / `## 约束` / `## 边界` | `## Direction` / `## Constraints` / `## Boundaries` |
     | `## 结论` / `## 详情` | `## Conclusion` / `## Details` |
     | `> 状态: 进行中` / `> 状态: doing` | `> Status: in progress` / `> Status: doing` |
     | `> 状态: todo` | `> Status: todo` |
     | `完成` / `失败` / `放弃` | `done` / `failed` / `abandoned` |
     | `已完成` | `done` |
     | `被取代` / `废弃` / `生效` / `待审核` | `superseded` / `retired` / `active` / `pending review` |

     Retired paths: `## 结果` `## 环境` `## 下一步` `## 当前状态` `## 相关实验` `## 代码变更 (diff)` `## 运行记录` `## data 产物清单` `## 日志` `## 进行中` `## 最近完成 (10 条)` `## Done (最近 10 条)` `## Base 基准计划` `## 已注册模块` `## 实验环境` `## 轮次` `## 目标` `## 背景` `## 方案与步骤` `## 方向` `## 约束` `## 边界` `## 结论` `## 详情` `## 数据清单` `## 工具清单` `> 状态: 进行中` `> 状态: doing` `> 状态: 完成 (` `> 状态: 失败 (` `> 状态: 放弃 (` `> 示例:` `## 相关迭代` `## 实验问题与范围` `## 假设与预期` `## 方案与配置` `## 关联` `## 项目上下文` `## 当前状态 · 下一步` `## 本次会话` `## 开放问题` `## 引用` `## 这是什么 / 何时使用` `## 如何更新` `## 索引` `## 改动面声明` `## 用户审核记录` `> 创建:` `> 来源:` `> 标签:` `> 宿主起始 commit:` `> 宿主结束 commit:` `# Data 公用数据` `# Utils 复用工具`

### [Fix] Description layer translated, behaviour unchanged
- **What**: all plugin-authored Chinese comments, `echo`/`printf` messages, `as_die` errors, commit hints, template guidance, entry-file prose, English-skill fragments, README and DEVELOPMENT text are English. Script logic, output verbs (`replaced`, `seeded`/`already`, `relocated`, `retired`/`kept`/`already gone`, `DRY-RUN`, manifest `CHANGED` lines) and exit codes are byte-stable.
- **Why**: `.zh-CN` is the place for Chinese; a mixed surface makes an English-only workflow impossible to keep consistent.
- **Migration**: handled by step 8a for scripts/templates; user documents keep their prose (the agent does not translate workspace content).
