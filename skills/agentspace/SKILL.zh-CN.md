---
name: agentspace
description: "面向已有 AGENTSPACE/ 目录项目的 AGENTSPACE 工作区流程。会话涉及本项目 plan、实验、代码改动、迭代、notes 或状态变更时激活; 先读 AGENTSPACE/AGENTS.md 并按其规则工作。与本项目无关的闲聊或无状态变化的纯问答不激活; 绝不初始化工作区。"
---

# AGENTSPACE 日常管理

## 0. 启动守卫

仅在以下两条都满足时进入:
1. 项目根存在 `AGENTSPACE/` 目录。
2. 会话涉及本项目的 plan、实验、代码改动、迭代、notes 或状态变更。

绝不自动初始化; 只有显式 `/agentspace-init` 才创建工作区。

## 1. 上下文

保持以下文件在上下文中: `AGENTSPACE/AGENTS.md`、`AGENTSPACE/env.md`、`AGENTSPACE/iterations.md`。做状态变更前或 compact 后重新读取。
恢复顺序: `AGENTS.md` → `env.md` → `iterations.md` → 涉及 plan 时读 `plan.md`。续接会话先提议消费等待中的 handoff; 否则读活动 plan 的 `progress.md` 当前状态。

## 2. 命令与约定

规则分级: `[MUST]`、`[SHOULD]`、`[MAY]`。工作区规则以 `AGENTSPACE/AGENTS.md` 为准。

### Plan 包(`dev-plan`、`exp-plan` 与 `research-plan`)

- **[MUST] 标题用英文且先确认** — 顶层 plan 只在用户同意后创建; 处于运行中 `research-plan` 包络内的子 plan 由研究控制器动词预授权创建。
- **[MUST] 使用模板** — 必需文件为 `plan.md`、`progress.md`、`content_index.md` 与固定 `content/` 分类; 可选根目录文档只能用白名单类型。

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--kind dev|exp|research] [--claim NNNN]
python3 AGENTSPACE/scripts/as.py run-trial <exp-id> --config-json '{"lr":0.01}' --seed 1
python3 AGENTSPACE/scripts/as.py envelope-status <research-id>
AGENTSPACE/scripts/start-plan.sh <id>
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "One-line result"
```

- 填好生成模板后运行 `start-plan.sh`; 它会校验 plan 包并把 `plan.md` 的 SHA-256 固定下来。
- **[MUST] 启动后绝不自动改 `plan.md`** — 发现问题写到 `progress.md` 的 Proposed contract changes 并报告用户。只有用户明确指出 plan 与章节后, 才能通过 `revise-plan.sh` 修改。
- 一个 `exp-plan` = 一个实验目标; 后续轮次留在同一包中。设计对齐用 `agentspace-better-exp`, 报告用 `agentspace-better-exp-report`。包永久位于 `plan/NNNN-slug/`; `plan/index.md` 记录 Status 与 Parent 真值, 根目录 `plan.md` 是其树形视图。
- **[MUST] 子计划归属与机器规则** — `research-plan` 在签署预算包络下完成实验与工程修复交织的长期科研任务(`rule/research.md`); 其子计划(`plan/index.md` 中 `Parent` 非 `-`)只能由所属研究循环处理(`research-new-child`、`run-trial`、`research-complete-child`)。硬中断含预算触顶与机器故障——机器故障立即报告且绝不自行修复宿主机(仅在显式开启时允许容器重启)。
- `content/config` 与 `content/examples` 是标准 plan 分类; `content/runs` 只存本机。每个文件或 bundle 都要登记到 `content_index.md`。
- 只有 `complete-plan.sh` 校验通过后才完成; 有可迁移教训时写入 notes。

### Iteration(只属于一个活动 plan)

- **[MUST] 先确认**, 且只对有意义的代码改动创建。
- `new-iteration.sh` 要求 plan 已启动, 并把关联记入 `progress.md`, 绝不改 `plan.md`。

```bash
AGENTSPACE/scripts/new-iteration.sh <plan-id> "This iteration's content"
AGENTSPACE/scripts/close-iteration.sh <id> "One-line result"
```

持续更新 `progress.md` 的 Current state 与任务（唯一日常状态面）。迭代 readme 只写 Goal、Code changes、宿主起止 SHA 与 Result; diff 用 `git diff <start>..<end>` 重放（不要把补丁存进被 git 忽略的 `data/`）。运行产物放该计划包的 `content/runs/r<N>/`（在 `content_index.md` 登记 `content/runs/r<N>/` 目录项）。状态流转脚本会自动提交自己改动的台账路径，传 `--no-commit` 可跳过。

- **[MUST] 发现非契约事实错误当场修正** — 在 `progress.md` 或 iteration 中凭证据修正; 对被证伪的笔记用 `as.py verify-note`、`supersede-note` 或 `retract-note` 让它退出默认视图。对 agent 而言 `plan.md` 永远只报告; 脚本维护的表用对应脚本修正。
- **[MUST] 收尾提交** — 更新 `progress.md` 的 Current state，并按具体路径提交剩余由 agent 改动的 `AGENTSPACE/` 文件（状态流转路径脚本已自动提交）。提交类型：`plan`、`iteration`、`notes`、`env`、`data`、`utils`、`register`、`docs`。Doctor 仅按需显式运行。

### 历史检索

- 历史经验: 先运行 `python3 AGENTSPACE/scripts/as.py recall "<query>"`(只检索已验证 active 笔记; `--include-unverified` / `--include-archived` 仅用于显式核查)或读 `AGENTSPACE/notes.md`。不要把直接 grep `notes/` 的结果当作当前事实——被取代/撤回/错误的旧笔记仍留在磁盘上供追溯; 直接打开单篇时先看顶部状态横幅, 非 active 一律不要套用。
- 小范围查 plan/iteration: `grep -rn <keyword> plan iterations`(跳过 `content/runs`)。
- 范围大或语义检索: 派 Explore subagent; 可复用结论写入 notes 并标来源 id(`as.py new-note` / `verify-note`; 过时笔记用 `supersede-note` 或 `retract-note` 退役)。
