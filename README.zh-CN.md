# AGENTSPACE

[English documentation](README.md)

跨平台插件, 为实验/迭代型项目提供 git 管理的 agent 工作区。它记录你计划做什么、改了什么、测出了什么、学到了什么, 并让这份记录与代码仓库分离。

工作方式:

- **交付** — 全部功能以 `skills/` 下的 agent skill 交付。ZCode 额外提供轻量的 `/agentspace-*` 命令包装。skill 是宿主 agent 加载并遵循的成套指令。
- **完整工作区** — `/agentspace-init`(无命令的平台运行 `agentspace-init` skill)创建独立的 `AGENTSPACE/` git 仓库, 并在项目根写入 `AGENTS.md` 引导文件。完整工作区包含 plan、iterations、exp、notes、env 与 handoff 模块, 以及登记项目自定义模块的 register。
- **轻量工作区** — `/agentspace-init-light` 只创建 plan 模块, 之后可用 `/agentspace-update` 扩展为完整工作区。
- **日常维护** — agent 在涉及实验、代码改动或项目迭代的会话中维护工作区状态, 并在里程碑提交。

轻量工作区照常部署完整的 `scripts/` + `templates/`, 但只有 plan 模块:

- **模块** — `plan.md` + `plan/`, 含完整的基准计划生命周期。
- **拒绝** — 模块流转脚本(iterations / exp / register / handoff)会退出并给出扩展提示。
- **扩展** — `/agentspace-update` 把它扩展为完整工作区, plan 数据与用户内容全部保留。

## 核心概念

- **工作区就是台账。** `AGENTSPACE/` 是项目内独立的 git 仓库; 本文所说的"台账"就是这个仓库及其中的记录。
- **plan → iteration 严格一对多。** 一个任务写成一个或多个 plan, 索引全局递增且永不复用。每个 iteration 是一次代码/状态变更, 必属且仅属一个 plan。
- **基准计划是不可变方向锚点。** 跨多个 plan 的方向在 `plan/base/` 锚定一次, 使用独立的 `base:NNNN` 计数。派生 plan 通过 `--base NNNN` 声明归属。用户审核后文件按校验和冻结, 偏离锚点成为必须交用户决断的显性事件。
- **入口是视图, 文件系统是真源。** `plan.md` 只维护 Todo 与最近 10 条 Done。`iterations.md` 只维护进行中与最近 10 条完成。完整历史在 `plan/index.md` 与 `iterations/index.md`。所有索引只由 `AGENTSPACE/scripts/` 改写。
- **模块决定内容放在哪里。** plan、iterations、exp、notes、env 与 handoff 默认创建; `data/` 与 `utils/` 按需启用; 项目自定义模块是自行定义的 `<name>.md` + `<name>/`, 登记在 `register.md`。
- **创建需要用户确认。** agent 先提议 plan、iteration 与实验登记, 得到同意后才创建。简单改动不建 plan, 也不建 iteration。
- **内容文档由 agent 撰写。** plan 文档、iteration readme 与 notes 使用 `templates/` 模板生成。
- **实验产物全量本地保存。** `iteration_NNNN/data/` 与 `exp/exp_data/` 已 gitignore, 不计大小都不入 git。
- **两种工作区模式。** hybrid(默认)允许工作区按原样引用 `AGENTSPACE/` 之外的数据与脚本。standalone 要求工作区运行所依赖的一切都位于 `AGENTSPACE/` 内; 外部引用要么复制进来, 要么通过 `.agentspace-whitelist` 豁免。用 `/agentspace-mode` 切换。
- **里程碑提交。** 每次重要状态变化后工作区提交一次: plan、iteration、exp 或基准计划的流转, 模块登记, note 写入, 环境变化。提交时 agent 会告知用户。
- **commit 规范覆盖关键代码仓库。** 关键仓库经用户确认后登记在 `.agentspace-repos`。每次 commit 必须先通过 `commit-check.sh` 门, 记账 id 与实验产物永不泄漏进代码仓库。

## 工作区结构

```
<项目>/
├── AGENTS.md                  # 根引导(英文): Project Background + Experiment Environment + Key Code Repositories + 读取规则
├── worktrees/  .locks/        # worktrees = 已弃用的并行泳道; .locks/ = 协同锁(按需创建, gitignore)
└── AGENTSPACE/                # 独立 git 仓库
    ├── AGENTS.md              # 核心入口(英文): Layout / Modules / Reading Rules / Discipline
    ├── plan.md                # 入口: Todo + Done(最近 10 条) + Base 基准计划
    ├── plan/{index.md, todo/, done/, base/}   # base/ = 不可变方向锚点
    ├── iterations.md          # 入口: 进行中 + 最近完成(10 条)
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}  # latest = 指向最新 iteration 的软连接
    ├── exp.md                 # 入口: Todo + Doing + 最近完成(10 条) — 一个 exp = 一个大目标(主动登记, 后续轮次归并, 已关闭的可重开)
    ├── exp/{index.md, todo/, doing/, done/}   # 实验手册生命周期 — 索引关联 plan/iteration/commit 点/配置
    ├── exp/exp_data/exp_NNNN/ # 完整实验记录(全量日志, 本机保存, gitignore, 关联 iteration 的 data/ 复制至此)
    ├── exp/exp_spec/exp_NNNN/ # 纳入 git 的实验配置(每个 exp 的配置契约)
    ├── env.md                 # 实验环境(容器 / conda / GPU / 依赖) — 唯一事实来源
    ├── data.md + data/        # 按需: 公用输入(训练集 / 权重 / 软连接, gitignore)
    ├── utils.md + utils/      # 按需: 复用工具(做图 / 机器状态 / 日志分析…)
    ├── notes.md + notes/      # 持久知识(带来源证据)
    ├── register.md            # 按需扩展模块(项目特定扩展)
    ├── handoff/               # 一次性会话交接(index.md 入 git, handoff_*.md 一次性且 gitignore)
    ├── .agentspace-version.json       # 工作区版本追踪
    ├── .agentspace-architecture.json  # 当前架构快照
    ├── .agentspace-repos              # 关键代码仓库登记处(只能由 scripts/repos.sh 改写)
    ├── .agentspace-whitelist          # 外部依赖白名单(standalone 模式)
    ├── .agentspace-parallel-workspace.txt  # 已弃用的并行工作区协同表(doing/test/merge + 异步便签, 按需创建, gitignore)
    ├── templates/  scripts/  .gitignore
```

## 安装

插件运行在受支持的宿主 agent 中: ZCode、Codex 或 Kimi。每个宿主各有原生清单(`.zcode-plugin/plugin.json`、`.codex-plugin/plugin.json`、`kimi.plugin.json`)与市场条目。

通过宿主的插件机制安装(市场或本仓库), 然后启用。安装始终由用户执行。

运行要求: 机器上需要有 `bash` 与 `python3`。工作区脚本是 bash; `python3` 负责 doctor 检查、基准计划的校验和与若干索引维护脚本。

## 快速开始

1. 安装并启用插件, 在宿主 agent 中打开项目。
2. 运行 `/agentspace-init`(无命令的宿主让 agent 运行 `agentspace-init` skill)。它会先询问项目目标、运行环境与关键代码仓库, 然后创建 `AGENTSPACE/`、做首次提交并写入项目根 `AGENTS.md`。
3. 照常工作。`agentspace` skill 维护 plan、iteration 与实验的当前状态, 并在里程碑提交工作区。`/agentspace-status` 查看总览; [使用](#使用)一节的脚本可手动执行各个流转。

## 使用

### Skill(全平台)

Skill 是功能交付单元, 也是宿主 agent 加载并遵循的成套指令, 在所有受支持平台上行为一致。每条开头写明触发方式:

- **自动** — 会话匹配触发条件时由 agent 加载。
- **仅显式** — 只有用户点名该 skill 或运行其命令时才执行。
- **场景** — 对话匹配较窄的触发条件(如请求基准计划、提到实验)时, agent 加载或提议它。

分类模型与描述预算见 [skills/SKILL-TAXONOMY.md](skills/SKILL-TAXONOMY.md)。

各 skill:

- **`agentspace`** — 自动, 限定在项目会话。涉及实验、代码改动或迭代的会话中的日常管理。项目无关的会话不介入。
- **`agentspace-init`** — 仅显式。初始化工作区。这是唯一的初始化入口; 工作区已存在时只报告状态, 不重复创建。
- **`agentspace-init-light`** — 仅显式。初始化只含 plan 模块的轻量工作区。iterations、exp 等模块不创建, 之后由 `/agentspace-update` 扩展。
- **`agentspace-update`** — 仅显式。把工作区迁移到当前插件版本。默认保守; `--force` 跳过计划确认。
- **`agentspace-doctor`** — 仅显式。深度健康检查: 确定性一致性、`--minor` 逐文件审查、`--major` 跨历史审计与 `--fix` 分级修复。
- **`agentspace-status`** — 仅显式。状态工作台: 项目总览、现状与非阻塞告警。
- **`agentspace-mode`** — 仅显式。切换工作区模式并管理依赖白名单。hybrid(默认)允许按原样引用 `AGENTSPACE/` 之外的数据与脚本; standalone 要求工作区运行所依赖的一切都在 `AGENTSPACE/` 内, 外部引用需复制进来或加入白名单。
- **`agentspace-handoff`** — 仅显式。分层 12–30k 上下文检查点(默认 deep 24k): 用户执行 `/agentspace-handoff-produce`(无命令平台直接调用 skill); skill 内部运行 extractor/生命周期并写出结构化会话摘要(演进主线、决策、死路、状态、验证) + 按预算机械抽取的近期 transcript 窗口。之后开新会话用 `/agentspace-handoff-consume` 消费; 不用平台 compact。可独立使用(`.handoff/`), 也可在 AGENTSPACE 工作区内使用。
- **`agentspace-base-plan`** — 场景: 用户要求建基准计划或锚定方向。`plan/base/` 下的不可变方向锚点, 使用独立计数与 `--base NNNN` 归属。它持有审核门: 草稿写好, 会话结束, 用户在文件上评论。激活时钉定校验和并冻结文件, doctor 负责审计。
- **`agentspace-exp`** — 显式: `/agentspace-exp`。场景: 实验意向时的一次性提议。实验记录: 一个 exp = 一个大目标, 其下容纳一组轮次。它持有登记门: 仅限主动、仅限新目标, 日常正确性验证默认不登记。同一目标的后续轮次归并进进行中的 exp, 已关闭的目标经 `reopen-exp.sh` 重开。设计对齐委托 `agentspace-better-exp`, 报告委托 `agentspace-better-exp-report`。
- **`agentspace-code-clean`** — 被动默认: 登记仓库每次 commit 前。主动层仅显式。两级卫生: `SKILL.md` 是默认规则层(commit 门、注释 MUST、commit 文本规则), `CLEANUP.md` 是后处理流程(任意范围清理既有代码/注释、改写 commit、安全重建历史)。
- **`agentspace-parallel`** — **已弃用(v1.7.0)**, 保留兼容, 只修缺陷。本地并行工作区, 合回方式类似 pull request。多 plan 并行默认走宿主 agent 的原生 worktree 能力, 该 skill 仅在用户明确要求或原生 worktree 不适用时使用。
- **`agentspace-better-exp`** — 场景: 用户选择登记实验之后。开跑前的实验设计讯问, 覆盖五个轴: 范围、基线与对照公平、测量准确、数据完整、可复现与终止。每次一问, 每问附推荐答案。
- **`agentspace-better-exp-report`** — 场景: 基于已记录实验数据写报告、总结或图时。作图与文字规范: 复用项目做图工具、色盲友好配色、误差棒注明 n。自完备是核心文字规则: 报告脱离产生它的会话也能独立读懂。

### 命令(ZCode 便捷入口)

ZCode 上常用显式流程各有斜杠命令, 经命令的 `skills:` 前置字段委托给对应 skill。无斜杠命令的平台直接让 agent 运行对应 skill, 例如"用 --minor 跑 agentspace-doctor"。

```text
/agentspace-init                                # 初始化            (skill agentspace-init)
/agentspace-init-light                          # 初始化轻量工作区: 仅 plan 模块(skill agentspace-init-light)
/agentspace-update [--force]                    # 迁移工作区        (skill agentspace-update)
/agentspace-doctor [--minor | --major] [--fix]  # 深度健康检查      (skill agentspace-doctor)
/agentspace-status                              # 状态工作台        (skill agentspace-status)
/agentspace-mode                                # 模式控制          (skill agentspace-mode)
/agentspace-exp [标题]                          # 登记实验: 登记门 + 生命周期(skill agentspace-exp)
/agentspace-handoff-produce [--name <名>] [--description <说明>]  # 上下文检查点(skill agentspace-handoff)
/agentspace-handoff-consume [--name <名>] [--keep | --archive]   # 新会话开始(skill agentspace-handoff)
```

初始化之后, agent 使用下列脚本。你也可以直接运行同样的命令:

```bash
AGENTSPACE/scripts/new-plan.sh "baseline reproduction"
AGENTSPACE/scripts/new-iteration.sh 1 "跑通训练 pipeline"
AGENTSPACE/scripts/close-iteration.sh 1 "acc=0.91, 达标"
AGENTSPACE/scripts/complete-plan.sh 1 done "复现成功"
AGENTSPACE/scripts/new-exp.sh "latency benchmark" --plan 1 --iteration 1     # 主动登记的实验记录(配置 → exp/exp_spec/), 一个 exp = 一个大目标
AGENTSPACE/scripts/complete-exp.sh 1 done "baseline 42ms vs 优化后 31ms" --commit "myrepo@a1b2c3d"
AGENTSPACE/scripts/reopen-exp.sh 1 "late follow-up"                          # 已关闭的目标经重开接纳后续轮次, 不为此新开 exp
AGENTSPACE/scripts/status.sh [插件版本]   # 状态摘要(版本可选, 传入可看漂移)
AGENTSPACE/scripts/doctor.sh             # 一致性检查/修复
```

- **plan 标题**必须能产出合规文件名 slug: 只接受小写英文词、数字与单连字符。空格转为连字符。含中文、大写或标点的标题在任何写入前被拒, 且不消耗 id。iteration 标题自由。
- **交接由命令驱动(无命令平台直接调用 skill)**: 用户想压缩上下文时执行 `/agentspace-handoff-produce`; skill 内部运行 extractor/生命周期, 语义命名(冲突拒绝, 绝不自动改名), 填充 12–30k 分层文件, 通过 check/finalize 后写索引。任何会话都可用, 不要求有进行中 plan; 在 AGENTSPACE 之外可独立使用 `./.handoff/`。produce 之后开新会话用 `/agentspace-handoff-consume` 消费; 不用平台 compact。doctor 审计残留一致性, 并报告过时情况(超过 7 天未被读取), 但不删除任何东西。`AGENTSPACE/scripts/status.sh` 列出待读取的 handoff。consume 先读; 默认删除, `--keep` 保留文件与索引行, `--archive` 移到 `handoff/archive/` 并删索引行。

## 关键代码仓库与 commit 规范

实验型项目通常在台账之外还有若干关键代码仓库。AGENTSPACE 让代码仓库保持干净, 记账全部留在工作区:

- **登记处** — 关键仓库登记在 `AGENTSPACE/.agentspace-repos`, 一行一路径(项目根内用相对路径, 树外用绝对路径)。登记与出册须用户显式确认, 只能由 `scripts/repos.sh` 改写。
- **commit 门(MUST)** — 在登记仓库执行任何 `git commit` 前, 先运行 `AGENTSPACE/scripts/commit-check.sh <仓库路径> "<message>"`, 仅 PASS 才提交。参数是登记仓库的检出路径; 它派生的 worktree(来自已弃用的并行 skill)会经主检出识别。门会阻断:
  - message 与新增代码/注释行中的记账 id(`plan:NNNN`、`base:NNNN`、`iteration_NNNN`、`exp_NNNN` 及变体拼写);
  - 实验输出特征(`events.out.tfevents.*`、顶层 `wandb/`、`mlruns/`、`lightning_logs/`);
  - 50 MB 及以上的 blob;
  - 任何 `AGENTSPACE/` 内容泄漏进代码仓库。
  被阻断的实验产物移入本轮 iteration 的 `data/`, 而非删除。
- **commit 文本质量** — 标题是对实际改动的一句话描述。不写实验/run 标识, 不写记账叙述。归属由 iteration readme 的宿主起始/结束 commit SHA 承担, 永不进入代码仓库。
- **代码卫生(内置)** — 登记仓库内的代码、注释与 commit 文本默认遵循 `agentspace-code-clean` 规则。注释 MUST 禁止反馈驱动与缺失上下文的残留、冗余复述、测试实例引用、过程叙述、机器标识与秘密。清理既有代码或历史仅在用户显式要求时按 CLEANUP 流程执行。
- **事后审计** — `scripts/doctor.sh` 审计关键仓库登记一致性与近期 commit 纪律, `/agentspace-doctor` 报告违规。两者都只报告, 绝不自动改写历史。

## 插件结构

```
.zcode-plugin/plugin.json         # ZCode 清单
.codex-plugin/plugin.json         # Codex 清单
kimi.plugin.json                  # Kimi 清单
marketplace.json                  # 市场清单
.agents/plugins/marketplace.json    # Agents 插件市场清单
icons/icon.png                    # 市场图标
commands/                         # ZCode 斜杠命令(轻量包装, 经 skills: 前置字段委托给 skill)
├── agentspace-init.md
├── agentspace-init-light.md
├── agentspace-update.md
├── agentspace-doctor.md
├── agentspace-status.md
├── agentspace-mode.md
├── agentspace-exp.md
├── agentspace-handoff-produce.md
└── agentspace-handoff-consume.md
skills/                           # 功能交付单元, 跨平台可移植
├── agentspace/                   # 日常管理(自动触发, 限定项目会话)
├── agentspace-init/              # 初始化(仅显式) + init 脚本 + 全部模板 assets
├── agentspace-init-light/        # 轻量初始化(仅显式), 仅 plan 模块 + init 脚本 + light assets
├── agentspace-update/            # 更新/迁移(仅显式) + 版本档案 + DEVELOPMENT.md
├── agentspace-doctor/            # 深度审计(仅显式)
├── agentspace-status/            # 状态工作台(仅显式)
├── agentspace-mode/              # 模式控制(仅显式)
├── agentspace-handoff/           # 会话交接(仅显式)
├── agentspace-exp/               # 实验记录: 登记门 + 生命周期(触发器, 命令 /agentspace-exp)
├── agentspace-code-clean/        # 登记关键仓库的两级卫生: SKILL.md 被动规则 + 仅显式 CLEANUP 流程
├── agentspace-parallel/          # 本地并行工作区, 合回方式类似 pull request(v1.7.0 起已弃用)
├── agentspace-better-exp/        # 实验设计讯问(场景触发)
└── agentspace-better-exp-report/ # 实验报告/作图写作规范(场景触发)
tests/  self-test.sh  verify-release.sh  rehearse-update.sh  new-version.sh  push-retry.sh   # 发布工具(仓库侧, 不随插件分发)
benchmark/                                                                                  # 发布线基准: 长程任务, baseline 与 AGENTSPACE 对照(仓库侧)
```

## 版本管理

- **档案** — 每个插件版本在 `skills/agentspace-update/versions/` 下保存 `CHANGELOG.md` + `architecture.json`, `/agentspace-update` 用这些档案迁移工作区。
- **前置检查** — 只读脚本先把关: 工作区(台账)必须干净、是独立 git 仓库, 且版本不比插件新。拒绝时不写入任何东西。
- **执行** — 确定性脚本替换插件管理的文件, 同步 `AGENTS.md`, 并校验结果。
- **原子性** — 任一步失败即回滚到更新前。
- **模式** — 默认保守模式在动任何文件之前确认计划, `--force` 只跳过这一步确认。

添加新版本的贡献指南见 `skills/agentspace-update/DEVELOPMENT.md`(英文)。

## 版本历史

- **v1.10.0**(2026-12-22)
  - 新增: handoff 升级为分层上下文检查点, 包含 curated 续接节、机械提取的近期 transcript 窗口、四档 token profile(compact、standard、deep、max)、draft/check/finalize 闸门与可选的 `--keep`/`--archive` 消费(默认删除)。
  - 修改: `/agentspace-handoff-produce` 与 `/agentspace-handoff-consume`(无命令平台直接调用 skill)成为用户入口, extractor 与生命周期保持内部化, 并支持独立 `.handoff/` 模式。
  - 修改: 部署的 handoff 脚本、模板、lib 辅助函数与 `.gitignore` 同步为分层格式; doctor 与续接指引在插件侧更新。
  - 新增: 仅开发使用的 handoff benchmark 赛道与发布门中的只读 benchmark 提示。
- **v1.9.4**(2026-12-04)
  - 修改: 两份 README 改为列表优先的结构, skill 表改为定义列表。
  - 修改: 可枚举的句子改为列表, 包括 commit 门阻断项与版本管理流程。
  - 修改: 版本历史每条压缩为一句话, 只写修改、新增、删除或修复的点, 不讲用法。
- **v1.9.3**(2026-12-03)
  - 修改: 核心文档、活跃 skill 正文、工作区 AGENTS.md 两版、两个模板与两篇命令文档按句重写, 删除历史/过程残留。
  - 修改: 压缩的分号句拆成完整句子, 有意的列表分隔符保留。
  - 修复: 已弃用的 parallel skill 不再要求每次收尾运行 doctor。
  - 修复: code-clean 示例地址改为文档专用地址。
- **v1.9.2**(2026-12-03)
  - 修改: `status.sh` 与 `mode --standalone` 恢复在各自检查中运行 doctor。
  - 修改: 工作区 AGENTS.md 两版不再把 doctor 写成固定步骤, 深度审计保持显式。
  - 新增: `t59` 固化 status/mode 与仅显式之间的边界。
- **v1.9.1**(2026-12-03)
  - 修改: doctor 改为完全仅显式, 收尾规则、`status.sh`、`mode --standalone` 与两个 init 脚本都不再运行它。
  - 修改: 工作区 AGENTS.md 两版、doctor skill 与脚本报错文字写明新规则。
  - 修改: 仅剩的脚本级调用在显式 `/agentspace-update` 事务内。
  - 新增: `t59` 证明 status 与 mode 都不会触发它。
- **v1.9.0**(2026-12-02)
  - 新增: `/agentspace-init` 与 `/agentspace-init-light` 安装的项目根 `AGENTS.md` 以 `## 中文场景沟通` 及 `### 禁词表` 结尾。
  - 修改: 两版根模板共享该段, 根模板预算提升到 6144 字节。
  - 新增: `t58` 固化段落位置与两条 init 路径。
- **v1.8.3**(2026-12-02)
  - 新增: doctor 打印快照报告头(HEAD、脏文件集哈希、时间), 并按 owner 分组脏文件。
  - 修改: 外部引用扫描跳过 `exp/exp_data/`、`data/` 与 `iterations/*/data/`, `--data-links` 按区域聚合绝对数据软链接。
  - 修改: `complete-plan` 在仍有未关闭 iteration 时拒绝。
  - 修复: `mode --list` 忽略空行, base-plan 与 register-module 流转补上提交提示。
  - 修改: changelog 逐项列出反馈中的已采用、已覆盖与不采用项。
- **v1.8.2**(2026-12-02)
  - 新增: `skills/SKILL-TAXONOMY.md` 把 14 个 skill 明确为 active(仅显式, 至多 256 字符)或 passive(自动触发, 至多 1024 字符)。
  - 修改: active 描述采用 xskills 固定开头加一行身份说明, passive 描述保留触发上下文。
  - 修改: 已弃用的 `agentspace-parallel` 属于 active, 描述压成最小标签 `Explicit-only: deprecated — absolutely forbidden to use.`。
  - 新增: `verify-release [17]` 与 `t56` 把开头与预算变成门禁。
  - 修复: `revise-iteration.sh` 与 doctor 读取了错误的索引列。
- **v1.8.1**(2026-12-02)
  - 修改: 1.6.1 → 1.8.1 链在保留模块上可执行, `retire-module` / `register-module` 能解析旧 registry 标题。
  - 修改: 索引链接改为文件相对, 并提供 `normalize-index` / `fix-plan-index` 迁移。
  - 新增: `update-verify --current` 供升级后审计。
  - 修改: 修正规则获得 `revise-iteration` 路径与三档明确边界。
  - 新增: doctor 以提示报告内容链接、数据工件、plan 生命周期与 notes 的 Status/Current/索引一致性。
  - 新增: notes 增加 Status/Supersedes/Current 字段, 以及 `notes-migrate` / `refresh-note-index`。
  - 修复: plan/run-log 表头与模板对齐, light edition 不能靠手建目录绕过, status、exp 报告语言与文档漂移得到修复。
- **v1.8.0**(2026-12-01)
  - 新增: 记录与可验证事实(代码、commit、`env.md`、当前索引)矛盾时, 发现即修正或删除, 并用 `corrected:` 行写明证据。
  - 修改: 修正做里程碑提交, 不设关闭闸门。
  - 修改: 生效的 `plan/base/` 文件不改写并报告用户, plan 文档正文与用户规则需用户确认。
  - 新增: doctor 对缺少证据的修正行只做提示。
- **v1.7.4**(2026-12-01)
  - 修改: 除 `.zh-CN` 版本外, 插件产出全部改为英文, 包括工作区脚本、模板、入口视图、索引表、skill、命令、README 与 DEVELOPMENT。
  - 修改: 结构层也改为英文, 包括节名、表头、状态词与占位注释。
  - 新增: 一次幂等的 `rename-schema` 动词按永久的新旧映射表迁移既有工作区。
  - 修改: `plan/base/` 保持不可变, 迁移后校验引用完整性。
  - 修改: `.gitignore` 改用英文用户区标记, `replace` 仍识别旧标记并保留用户区。
- **v1.7.3**(2026-11-25)
  - 删除: examples 与 tests 退出内置集合, 可复用的配置与测试脚本归代码仓库。
  - 修改: `env.md` 成为实验环境的唯一事实来源。
  - 修改: `data` 与 `utils` 改为按需模块, 由 `optional-module.sh enable|disable` 管理。
  - 修改: 登记实验的配置移到 `exp/exp_spec/`。
  - 新增: `seed` 与 `retire-module` 两个动词、引用普查、新旧路径映射表与断链零增量校验。
  - 修改: 有内容的旧模块保留并登记, 不删除, 基准计划不改写。
  - 修改: 模块节改为放置决策表, iteration readme 模板新增运行记录表与 `data/runs/r<N>/`, doctor 新增只报告的组织提示。
- **v1.7.2**(2026-11-25)
  - 修改: 工作区 AGENTS.md 两版改写为英文并精简(完整版 18332 → 12070 字节, 轻量版 10251 → 8382 字节), 规则一条不少。
  - 新增: `sync-agents-md` 经托管节标题别名迁移 AGENTS.md, 一行指令覆盖两种 edition。
  - 修改: light 工作区扩展路径补全, `expand-light` 补齐迭代索引, 校验拒绝残留的 light 标记。
  - 修改: 日常 skill 从 118 行减到 69 行, 描述合计从 7714 字符减到 5252 字符, 并新增体量门禁。
  - 修改: 里程碑提交逐路径暂存, 八处内联表格行改写合并为 `as_set_row_cells`。
  - 新增: `t45` / `t46`, 演练覆盖预埋标记工作区与 light → full 路径。
- **v1.7.1**(2026-11-25)
  - 新增: 四个更新脚本承接确定性步骤, 即 `update-preflight.sh`、`update-assets.sh`、`update-verify.sh` 与显式根路径的 `update-version.sh`。
  - 修改: 更新是原子的, 拒绝发生在计划确认阶段, 任一步失败即回滚。
  - 修改: 降级、脏台账、没有自己 git 仓库的台账、托管目标是符号链接或版本链有缺口, 都在写入前阻断。
  - 修改: `.gitignore` 分为插件管理区与更新后继续生效的工作区自定区。
  - 修改: AGENTS.md 迁移改为基线整体同步, 更新 skill 中英对齐。
  - 新增: `t42` / `t43` / `t44`。
- **v1.7.0**(2026-11-25)
  - 修改: `agentspace-parallel` 弃用并保留为只修缺陷, 多 plan 并行默认走宿主 agent 的原生 worktree 能力。
  - 修改: 该 skill 仅在用户明确要求或原生 worktree 不适用时使用。
  - 修改: 工作区 AGENTS.md 的并行工作区约定补上原生 worktree 默认规则, 包括合回时每个 plan 每仓库恰好一个 squash commit。
  - 修改: skill 描述与正文带弃用闸门, plan/iteration 模板不再指向该 skill。
  - 新增: `t41`。
- **v1.6.1**(2026-09-24)
  - 修改: 一个 exp = 一个大目标下的一组实验轮次, 新目标走登记门, 后续轮次归并进进行中的 exp。
  - 新增: `reopen-exp.sh` 重开已关闭目标(done → doing), 此前结论保留在手册日志节。
  - 修改: `complete-exp` 只在目标有结论时关闭。
  - 修复: `as_remove_row_section` 按节名逐字匹配, 含括号的节名不再静默失败。
  - 新增: `t40`, 双语 skill、AGENTS.md 资产与 README 同步。
- **v1.6.0**(2026-09-13)
  - 新增: skill `agentspace-init-light` 与命令 `/agentspace-init-light`, 提供只含 plan 模块的轻量工作区。
  - 新增: `lib.sh as_require_module` 让模块流转脚本拒绝并给出扩展提示。
  - 修改: `complete-plan` 在 notes 模块缺席时适配收尾提示。
  - 修改: 更新流新增 light → full 扩展契约。
  - 新增: 发布门 [15] 检查 init-light 资产契约。
- **v1.5.3**(2026-09-12)
  - 修改: 注释必须自洽于当前代码, 禁止反馈驱动与缺失上下文的注释。
  - 修改: 四类分级拆成逐条 MUST, 过程叙述从 WARN 升为 MUST。
  - 新增: 一条 MUST 禁止机器指纹(IP、主机名、用户路径)与秘密。
  - 修改: 注释规则明确约束 commit 文本, SKILL 描述精简为必读本文。
- **v1.5.2**(2026-09-11)
  - 新增: `new-plan.sh --claim NNNN` 为并发泳道原子占用指定 id。
  - 修改: commit 门经主检出识别注册仓库的泳道 worktree。
  - 新增: `parallel-workspace.sh --worktree` 按规范布局建泳道。
  - 修复: `--recv` 不再回显自己的广播, doctor [0] 在台账有脏文件时点名活跃泳道。
- **v1.5.1**(2026-09-11)
  - 修改: 结果门按节内容判断, 不再依赖模板注释是否存在。
  - 修改: 流转脚本打印里程碑提交的精确路径清单。
  - 修改: commit 门拒绝空暂存, 并新增 `--commit`。
  - 修改: handoff consume 先输出快照再销毁。
- **v1.5.0**(2026-09-10)
  - 新增: 基准计划, 即 `plan/base/` 下的不可变方向锚点, 带独立 `base:NNNN` 计数与 `--base NNNN` 归属。
  - 新增: 三个生命周期脚本、校验和钉定的激活冻结、doctor [17] 不可变审计与 commit 门禁 base id。
  - 新增: 第 13 个 skill `agentspace-base-plan`, 持有用户审核流。
- **v1.4.0**(2026-09-09)
  - 修改: `agentspace-code-clean` 改为两层, 即 SKILL.md 被动规则层与仅显式的 CLEANUP.md。
  - 新增: 代码卫生成为 AGENTS.md 内置规则。
  - 修改: changelog 与 README 按融合后的 commit 文本规则聚焦。
- **v1.3.1**(2026-09-09)
  - 新增: `/agentspace-exp` 命令与触发 skill。
  - 修改: better-exp-report 的文字规范改为社区默认判据。
  - 修改: 双 README 改为单行式 skill 与版本摘要, 发布门描述上限收紧到 1000 字符。
- **v1.3.0**(2026-09-08)
  - 新增: 实验记录(exp 模块), 含主动登记、todo/doing/done 手册生命周期与三个脚本。
  - 新增: 配置强制入 `examples/exp_spec/`, 全量记录存 `exp_data/`, commit 门禁 exp id, doctor [16] 一致性。
  - 新增: `agentspace-better-exp` 与 `agentspace-better-exp-report` 两个 skill。
- **v1.2.5**(2026-09-08)
  - 修改: `agentspace-code-clean` 英文描述从 1094 字符减到 890 字符, 适应宿主 1024 字符上限。
- **v1.2.4**(2026-09-08)
  - 修复: 三份描述含冒号加空格序列, 导致 PyYAML 宿主加载失败。
  - 新增: 发布门按真实 YAML 解析前置字段。
- **v1.2.3**(2026-09-08)
  - 修复: `parallel-workspace.sh` 增加 GNU date 回退、拒绝尾随反斜杠, 并幂等重写 MERGELOCK。
- **v1.2.2**(2026-09-08)
  - 修改: `as_lock` 增加获取等待上限、占位 pid 与 pid 复用 mtime 宽限。
- **v1.2.1**(2026-09-07)
  - 修改: `new-plan` 在任何写入前拒绝不合规 slug, 且不消耗 id。
- **v1.2.0**(2026-09-07)
  - 新增: `parallel-workspace.sh` 共享 plan 状态表、异步便签、单文件锁与 15 分钟 stale 接管的独占 merge 槽。
- **v1.1.0**(2026-09-07)
  - 新增: AGENTS.md 用户规则节与两条纪律 MUST。
  - 新增: commit 门只报告的扩网候选、doctor `--major` 块 6/7 与 code-clean 批量注释审查。
- **v1.0.1**(2026-09-05)
  - 修复: `agentspace-parallel` 改动面交集不阻塞准入, 唯一阻塞点钉在合回。
- **v1.0.0**(2026-09-05)
  - 新增: skill `agentspace-parallel`, 含按 plan 泳道与 CAS squash 合回。
  - 修复: plan/iteration 创建脚本在分配 id 前先加锁。
- **v0.6.4**(2026-09-01)
  - 修改: commit 门把记账 id 禁令扩展到新增 diff 行。
  - 修改: skill 更名为 `agentspace-code-clean`。
  - 新增: 发布工具自食防护。
- **v0.6.3**(2026-08-19)
  - 新增: Kimi 兼容清单(`kimi.plugin.json`)、三清单版本同步与发布校验。
- **v0.6.2**(2026-08-16)
  - 新增: Codex 插件清单与发布校验。
- **v0.6.1**(2026-08-15)
  - 新增: commit 文本质量, 含门、doctor 空标题规则与 `agentspace-commit` 质量 rubric。
  - 新增: doctor 三维 commit 审计。
- **v0.6.0**(2026-08-15)
  - 新增: 关键代码仓库登记处(`.agentspace-repos` + `repos.sh`)、skill `agentspace-commit`、`commit-check.sh` 门与 doctor 登记/事后审计。
  - 新增: status 关键代码仓库分区、init 登记步骤与 standalone 白名单豁免。
- **v0.5.3**(2026-08-11)
  - 修改: status 近期动态拆为四个分区。
  - 新增: 会话入口"最近关闭"锚点、`/agentspace-status` 版本闸门与三方验证修复。
- **v0.5.2**(2026-08-07)
  - 新增: `/agentspace-mode` 命令、工作区模式控制(hybrid / standalone)、外部依赖白名单与 doctor standalone 检查。
- **v0.5.1**(2026-08-06)
  - 修复: 风险审计发现的问题, 覆盖 `complete-plan`、doctor 守卫、handoff consume、update-version 写入、Python 3.6 兼容、索引原子追加、脚本模式与 status 近期动态。
- **v0.5.0**(2026-08-06)
  - 新增: `/agentspace-status` 命令与 skill, `status.sh` 围绕总览、版本、推进与近期动态重写。
- **v0.4.1**(2026-08-05)
  - 新增: handoff doctor 审计(一致性、过时)、status 摘要与全链重放回归测试。
  - 修复: cleanup 批量、风险审计、bash 生态硬化与升级链缺口。
- **v0.4.0**(2026-08-05)
  - 新增: handoff 模块, 提供一次性 produce/consume。
  - 修改: 命令统一为 `/agentspace-*` 前缀(破坏性)。
- **v0.3.3**(2026-08-05)
  - 修改: 原子写补全, `--fix` 容忍标题漂移并显示失败。
  - 修复: update-version 锚点兼容旧版。
- **v0.3.2**(2026-08-05)
  - 修改: 教训提炼升级为 MUST, 更新迁移台账逐项记录已应用/跳过。
- **v0.3.1**(2026-08-05)
  - 新增: doctor 链接级回链、版本元数据检查、ID 并集扫描与 status 推进总览。
  - 修复: `update-version` 工作目录与 init 自检。
- **v0.3.0**(2026-08-04)
  - 新增: `/agentspace-doctor` 深度健康检查, 含确定性核心、逐文件审查、跨历史审计与分级 `--fix`。
- **v0.2.12**(2026-08-04)
  - 新增: notes ↔ iteration 回链纪律。
- **v0.2.11**(2026-08-04)
  - 修改: 在 skill 文本中加固更新流程。
- **v0.2.10**(2026-08-02)
  - 修复: 外部审计的 5 项发现。
- **v0.2.9**(2026-08-02)
  - 修改: 日常 skill 精简, 中文 skill 修复。
- **v0.2.8**(2026-08-02)
  - 新增: iteration readme 自动记录宿主起始/结束 commit。
- **v0.2.7**(2026-08-02)
  - 新增: 知识提炼流程(SHOULD)与 notes 标签列。
- **v0.2.6**(2026-08-02)
  - 新增: doctor 检查续接块新鲜度与占位符漂移。
- **v0.2.5**(2026-08-02)
  - 新增: 收尾协议、结果节质量闸门与 MUST 规则分级。
- **v0.2.4**(2026-08-02)
  - 修复: v0.2.3 的模板回归(重复节)。
- **v0.2.3**(2026-08-02)
  - 修改: iteration 重新定义为代码/状态变更步骤, 模板改为"代码变更"。
- **v0.2.2**(2026-08-02)
  - 修改: 脚本改为英文。
  - 修复: CJK slug 截断。
- **v0.2.1**(2026-08-02)
  - 新增: data 与 examples 模块。
- **v0.2.0**(2026-07-31)
  - 修改: skill 以英文为主, `/agentspace-update` 按变更日志迁移。
- **v0.1.0**(2026-07-31)
  - 新增: 初始版本, 含 plan + iteration 双主线、入口视图与 scripts 独占索引。

各版本详细变更与迁移指引见 `skills/agentspace-update/versions/`。

## License

MIT
