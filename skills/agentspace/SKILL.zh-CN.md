---
name: agentspace
description: "面向已有 AGENTSPACE/ 目录项目的 AGENTSPACE 工作区流程。会话涉及本项目实验、plan/iteration 工作、代码改动、实验记录、notes 或状态查询时激活; 先读 AGENTSPACE/AGENTS.md 并按其规则工作。与本项目无关的闲聊或无状态变化的纯问答不激活; 绝不初始化工作区(初始化只走显式 /agentspace-init)。"
---

# AGENTSPACE 日常管理

## 0. 启动守卫

按顺序判断, 任一不满足则静默退出(不提及本 skill, 按普通请求处理):
1. 项目根存在 `AGENTSPACE/` 目录
2. 当前会话涉及**本项目**的实验 / 代码改动 / 迭代 / 状态变更

绝不允许自动初始化 AGENTSPACE — 只有显式 `/agentspace-init` 可以。

## 1. 上下文

确保以下文件的内容在当前上下文中; 不确定(如 compact 之后)或**做任何状态变更前**, 先重新读取: `AGENTSPACE/AGENTS.md`(模块规则与纪律)、`AGENTSPACE/env.md`(实验环境)、`AGENTSPACE/iterations.md`(迭代状态)。

恢复序列(会话开始/状态不确定时): `AGENTS.md` → `env.md` → `iterations.md` → `plan.md`(任务相关时) → `exp.md`(有登记实验时)。续接会话: 若 `handoff/index.md` 有等待的 handoff, 提议消费最新的一份(绝不自动消费——handoff skill 仅显式); 否则读 `iterations/latest/readme.md` 的"当前状态 · 下一步"。

## 2. 命令与约定

规则分级: `[MUST]` = 违反会造成损坏或不可逆, 必须执行; `[SHOULD]` = 最佳实践; `[MAY]` = 可选。模块规则、commit 门、scripts-only、收尾与相互引用都在 `AGENTSPACE/AGENTS.md`, 此处不再重复。

### Plan(一个任务可拆成多个 plan)

- **[MUST] 标题只用英文** — plan 标题会成为文件名。
- **[MUST] 先向用户确认** — 先说明 plan 涵盖什么, 经同意后才创建。
- **[MUST] 只用于有界的工作** — plan 用于实现功能、修复 bug、重构、做实验、做结构性变更; 快速确认、搜索、读文件、回答问题一律不建。

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--base NNNN] [--claim NNNN]   # 输出 plan:NNNN; --base 关联方向锚点; --claim 原子占用指定 id(并行泳道)
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "One-line result"   # 先填好 plan 文档的"结果"节 — 占位符未替换时脚本会拒绝
```
- 创建: 运行 `new-plan.sh`, 再填写 `plan/todo/NNNN-*.md`(目标 / 背景 / 步骤)。方向锚点: agentspace-base-plan skill。
- 完成(SHOULD, 运行之后): 回顾本 plan 的 iterations, 把可迁移的教训提炼成 notes(`templates/note.md`, 来源 `plan:NNNN`)。

### Iteration(必属且仅属一个 plan)

- **[MUST] 先向用户确认**, 且只对有意义的代码变更创建 — 实现功能的步骤、重构、伴随实验验证的变更; 简单改动不建。
- 一个 plan 跨多个 commit, 一个 commit 也可能跨多个 iteration: 两者没有一一对应。

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "This iteration's content"   # 输出 iteration_NNNN
AGENTSPACE/scripts/close-iteration.sh <id> "One-line result"   # readme 的"结果"节写好之后
```
readme 约定 — 工作过程中保持"当前状态 · 下一步"与"日志"更新:
- "代码变更 (diff)": 每个涉及文件一行 `- 文件: path/to/file`; 涉及代码变更时另存 `git -C <host> diff <start>..<end> > data/diff-<start>..<end>.patch` 并在此登记。
- 运行记录: readme 的"运行记录"表每轮一行(参数 / 配置 / 结果 / 运行目录), 产物放 `iteration_NNNN/data/runs/r<N>/`。不属于某次运行的实验产物也进 `iteration_NNNN/data/`(已 gitignore)。
- 关闭之后(SHOULD): 可迁移的教训写成 notes(`templates/note.md`, 来源 `iteration_NNNN`), 回链本 readme。

### 实验 → agentspace-exp skill

**[MUST]** 实验记录一律经 agentspace-exp skill — 显式 `/agentspace-exp` 命令, 或用户接受其一次性提议。一个 exp = 一个大目标: 同一目标的后续轮次归并进行中 exp, 绝不一轮一个新 exp。目标已关闭时, 先重开 exp 再做后续轮次。开发收尾的正确性验证未经用户确认不登记。生命周期脚本是该流程的执行机制, 不是替代品: 登记/设计对齐先行。

**[MUST] 发现历史错误当场修正** — 记录与可验证的当前事实(代码/commit、`env.md`、当前索引表)矛盾时, 在本会话内修正或删除错误表述, 并在其 Log/相关迭代节追加 `- <日期> corrected: … (evidence: …)`(无该节时用 `> correction: …` 行), 然后做里程碑提交。脚本维护的 Summary/Result 单元格用 `scripts/revise-iteration.sh` 修正 — 绝不手改 `iterations.md` / `iterations/index.md`。三档: 生效的 `plan/base/` 文件只报告; plan 事实与簿记可凭证据修正; plan 目标/方向/验收与用户规则须用户确认。不设关闭闸门。

### 历史检索(结果定位 / 哪个 plan 动过文件 Y)

- 小范围: `grep -rn <关键词> plan iterations notes`(排除 `data/`)。
- 同义词、描述性措辞或范围大: 派 subagent(Explore)读 readme 的"代码变更 (diff)"/"结果"节归纳。
- 可复用的检索结论记入 notes, 带来源 id。

## 3. 里程碑提交

触发点清单在 AGENTS.md(纪律)。只暂存本次改动涉及的路径, 绝不整库暂存:
```bash
git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"
```
type: `plan` / `iteration` / `exp` / `notes` / `env` / `data` / `utils` / `register` / `docs`。提交后告知用户。本流程只提交 AGENTSPACE 仓库; 宿主代码状态用 commit SHA 记录, 需要时把对宿主 HEAD 的 diff 存到 `data/`。深度审计: 显式 `/agentspace-doctor` 命令(`--minor` | `--major [--fix]`)— 绝不自动触发。
