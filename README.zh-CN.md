# AGENTSPACE

跨平台插件, 为实验/迭代型项目提供 **git 管理的 agent 工作区**。

全部功能以 agent skill 交付 — 三个受支持平台(ZCode / Codex / Kimi)都从 `skills/` 加载。支持斜杠命令的平台(ZCode)额外获得委托给 skill 的轻量 `/agentspace-*` 命令包装。通过显式初始化(ZCode: `/agentspace-init`; 其他平台: 让 agent 运行 `agentspace-init` skill)在项目根目录创建 `AGENTSPACE/`(独立 git 仓库) + 项目根 `AGENTS.md` 引导文件 — 或 `/agentspace-init-light`(skill `agentspace-init-light`)创建仅含 plan 模块的轻量工作区。之后 agent 在涉及实验/代码改动/项目迭代的会话中自动按规范维护工作区状态, 并在里程碑时自动提交。

**轻量工作区**只含 plan 模块 — `plan.md` + `plan/`(含完整 base plan 生命周期), 但 scripts/ + templates/ 整套照常部署。模块流转脚本(iterations/exp/register/handoff)会拒绝并给出可操作提示, `/agentspace-update` 可扩展为完整工作区(plan 数据与用户内容全保留)。

## 核心概念

- **plan → iteration 严格一对多**: 一个任务写成一个或多个 plan(全局递增索引, 永不复用)。每个 iteration 是 plan 内的一次代码/状态变更, 必属且仅属一个 plan
- **基准计划是不可变方向锚点**: 跨多个 plan 的方向在 `plan/base/` 锚定一次(独立 base:NNNN 计数)。派生 plan 经 `--base NNNN` 声明归属。用户审核后文件按校验和冻结, 偏离锚点成为必须交用户决断的显性事件
- **入口是视图, 文件系统是真源**: `plan.md` 只维护 Todo + 最近 10 条 Done, `iterations.md` 只维护进行中 + 最近 10 条完成。完整历史在 `plan/index.md`/`iterations/index.md`。所有索引由 `AGENTSPACE/scripts/` 下的脚本改写, agent 不手编表格
- **内容文档由 agent 撰写**: plan 文档、iteration readme、notes 等使用 `templates/` 模板直接生成
- **实验产物全量本地保存**: `iteration_NNNN/data/` 已 gitignore, 不入 git
- **关键代码仓库 commit 规范**: 关键仓库登记在 `.agentspace-repos`(登记须用户确认)。每次 commit 前必须先通过 `commit-check.sh` 门 — 记账 id 与实验产物永不泄漏进代码仓库(见下文"关键代码仓库与 commit 规范")

## 工作区结构

```
<项目>/
├── AGENTS.md                  # 根引导(英文): Project Background + Experiment Environment + Key Code Repositories + 读取规则
├── worktrees/  .locks/        # 已弃用的 agentspace-parallel 泳道与协同锁(按需创建; gitignore)
└── AGENTSPACE/                # 独立 git 仓库
    ├── AGENTS.md              # 核心入口(英文): Layout / Modules / Reading Rules / Discipline
    ├── plan.md                # 入口: Todo + Done(最近10条) + Base 基准计划
    ├── plan/{index.md, todo/, done/, base/}   # base/ = 不可变方向锚点
    ├── iterations.md          # 入口: 进行中 + 最近完成(10条)
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}
    ├── exp.md                 # 入口: Todo + Doing + 最近完成(10条) — 一个 exp = 一个大目标(主动登记; 后续轮次归并, 已关闭的可重开)
    ├── exp/{index.md, todo/, doing/, done/}   # 实验手册生命周期; 索引关联 plan/iteration/commit 点/配置
    ├── exp/exp_data/exp_NNNN/ # 完整实验记录(全量日志; 本机保存, gitignore; 关联 iteration 的 data/ 复制至此)
    ├── env.md                 # 实验环境(容器 / conda / GPU / 依赖)— 唯一事实来源
    ├── data.md + data/        # 按需: 公用输入(训练集 / 权重 / 软连接; gitignore)
    ├── utils.md + utils/      # 按需: 复用工具(做图 / 机器状态 / 日志分析…)
    ├── notes.md + notes/      # 持久知识(带来源证据)
    ├── register.md            # 按需扩展模块(项目特定扩展)
    ├── handoff/               # 一次性会话交接(index.md 入 git; handoff_*.md 一次性, gitignore)
    ├── .agentspace-version.json       # 工作区版本追踪
    ├── .agentspace-architecture.json  # 当前架构快照
    ├── .agentspace-repos              # 关键代码仓库登记处(只能由 scripts/repos.sh 改写)
    ├── .agentspace-whitelist          # 外部依赖白名单(standalone 模式)
    ├── .agentspace-parallel-workspace.txt  # 已弃用的并行工作区协同表(doing/test/merge + 异步便签; 按需创建, gitignore)
    ├── templates/  scripts/  .gitignore
```

## 安装

通过所在平台支持的插件机制安装并启用本仓库 — 仓库自带三个受支持平台(ZCode / Codex / Kimi)的原生清单, 安装始终由用户执行。

## 使用

### Skill(全平台)

Skill 是功能交付单元 — 在所有受支持平台上行为一致。标注"仅显式"的 skill 只在用户点名时触发(在 ZCode 上也可用下方命令)。

分类与描述预算见 [skills/SKILL-TAXONOMY.md](skills/SKILL-TAXONOMY.md): active 仅显式调用, 描述只是短路由标签。passive 由 agent 依据描述自动判断触发, 描述需要足够上下文。已弃用的 parallel 属于 active(仅显式)。

| Skill | 触发方式 | 功能 |
| --- | --- | --- |
| `agentspace` | 自动(带守卫) | 涉及实验/代码改动/迭代的会话中的日常管理; 项目无关会话不介入 |
| `agentspace-init` | 仅显式 | 初始化工作区 — 唯一入口, 幂等 |
| `agentspace-init-light` | 仅显式 | 初始化轻量工作区 — 仅 plan 模块(plan + 基准计划; iterations/exp/... 不初始化; 之后经 /agentspace-update 扩展) |
| `agentspace-update` | 仅显式 | 把工作区迁移到当前插件版本; 默认保守, `--force` 激进 |
| `agentspace-doctor` | 仅显式 | 深度健康检查 — 确定性一致性 + `--minor` 逐文件审查 + `--major` 跨历史审计 + `--fix` 分级修复 |
| `agentspace-status` | 仅显式 | 状态工作台 — 项目总览、现状、软告警 |
| `agentspace-mode` | 仅显式 | 工作区模式切换(默认 hybrid / standalone); 管理依赖白名单 |
| `agentspace-handoff` | 仅显式 | 一次性会话交接 — 收尾时 produce 上下文快照, 下次会话 consume(读后即删) |
| `agentspace-base-plan` | 场景 — 用户要求建基准计划/锚定方向 | 基准计划 — `plan/base/` 下的不可变方向锚点(独立计数, 派生 plan `--base NNNN` 关联); 持有审核门: 草稿写好后结束会话, 用户在文件上评论; 激活钉定校验并冻结文件(doctor 审计) |
| `agentspace-exp` | 显式 — `/agentspace-exp`; 场景 — 实验意向时的一次性提议 | 实验记录 — 一个 exp = 一个大目标(其下容纳一组轮次): 持有登记门(仅限主动、仅限新目标; 开发收尾的正确性验证绝不登记)并驱动手册生命周期; 同一目标的后续轮次归并进行中 exp(已关闭的经 reopen-exp.sh 重开), 绝不一轮一个新 exp; 设计对齐委托 agentspace-better-exp, 报告委托 agentspace-better-exp-report |
| `agentspace-code-clean` | 被动默认 — 登记仓库每次 commit 前; 主动层仅显式 | 两级卫生 — SKILL.md 为默认规则层(commit 门、注释 MUST、commit 文本规则; 融合 x-code-clean 与 x-better-commit 并集), CLEANUP.md 为仅显式的后处理流程(任意范围清理既有代码/注释、改写 commit、安全重建历史) |
| `agentspace-parallel` | **已弃用(v1.7.0)** — 仅用户明确要求、或原生 worktree 不适用时使用(agent 附理由提议一次, 用户确认); 多 plan 并行默认走宿主 agent 的原生 worktree 能力 | 本地 PR-like 并行工作区 — 每个 plan 一条泳道, 泳道内实施与验证, 用户确认后 CAS squash 合回主线恰好一个 commit; 保留, 只修缺陷 |
| `agentspace-better-exp` | 场景触发 — 用户选择登记实验之后 | 开跑前的实验设计讯问 — 五轴(范围、基线与对照公平、测量准确、数据完整、可复现与终止), 每次一问并附推荐答案 |
| `agentspace-better-exp-report` | 场景触发 — 基于已记录实验数据写报告/总结/图时 | 实验报告的作图与文字规范 — 复用项目做图工具、色盲友好配色、误差棒注明 n; 自完备是核心文字规则 |

### 命令(ZCode 便捷入口)

ZCode 上每个显式 skill 另有斜杠命令, 经命令的 `skills:` 前置字段委托给对应 skill。无斜杠命令的平台直接让 agent 运行对应 skill — 如"用 --minor 跑 agentspace-doctor"。

```text
/agentspace-init                                # 初始化            (skill agentspace-init)
/agentspace-init-light                          # 初始化轻量工作区 — 仅 plan 模块(skill agentspace-init-light)
/agentspace-update [--force]                    # 迁移工作区        (skill agentspace-update)
/agentspace-doctor [--minor | --major] [--fix]  # 深度健康检查      (skill agentspace-doctor)
/agentspace-status                              # 状态工作台        (skill agentspace-status)
/agentspace-mode                                # 模式控制          (skill agentspace-mode)
/agentspace-exp [标题]                          # 登记实验 — 登记门 + 生命周期(skill agentspace-exp)
/agentspace-handoff-produce [--name <名>] [--description <说明>]  # 会话收尾(skill agentspace-handoff)
/agentspace-handoff-consume [--name <名>] [--keep]                # 会话开始(skill agentspace-handoff)
```

之后, agent 在涉及实验/代码改动/迭代的会话中自动管理工作区:

```bash
AGENTSPACE/scripts/new-plan.sh "baseline reproduction"
AGENTSPACE/scripts/new-iteration.sh 1 "跑通训练 pipeline"
AGENTSPACE/scripts/close-iteration.sh 1 "acc=0.91, 达标"
AGENTSPACE/scripts/complete-plan.sh 1 done "复现成功"
AGENTSPACE/scripts/new-exp.sh "latency benchmark" --plan 1 --iteration 1     # 主动登记的实验记录(配置 → exp/exp_spec/); 一个 exp = 一个大目标, 后续轮次归并进它
AGENTSPACE/scripts/complete-exp.sh 1 done "baseline 42ms vs 优化后 31ms" --commit "myrepo@a1b2c3d"
AGENTSPACE/scripts/reopen-exp.sh 1 "late follow-up"                       # 已关闭的目标经重开接纳后续轮次, 不为此新开 exp
AGENTSPACE/scripts/status.sh      # 状态摘要
AGENTSPACE/scripts/doctor.sh      # 一致性检查/修复
```

plan 标题必须能产出合规文件名 slug — 只接受小写英文词、数字与单连字符(空格转为连字符。含中文/大写/标点的标题在任何写入前被硬拒, 且不消耗 id)。iteration 标题自由。

一次性交接在任何会话都可用, 不要求有进行中 plan。`/agentspace-handoff-produce` 采用语义命名 — 冲突会拒绝, 绝不自动改名。doctor 审计该模块的残留一致性与过时情况(超 7 天未消费只报告, 绝不自动删除)。`AGENTSPACE/scripts/status.sh` 列出待消费 handoff。

## 关键代码仓库与 commit 规范

实验型项目通常在台账之外还有若干关键代码仓库。AGENTSPACE 让代码仓库保持干净, 记账全部留在工作区:

- **登记处**: 关键仓库登记在 `AGENTSPACE/.agentspace-repos`(一行一路径)。登记/出册始终须用户显式确认, 只能由 `scripts/repos.sh` 改写
- **commit 门(MUST)**: 在登记仓库执行任何 `git commit` 前, agent 先运行 `AGENTSPACE/scripts/commit-check.sh <仓库> "<message>"`, 仅 PASS 才提交。阻断项: message **与新增代码/注释行**中的记账 id(`plan:NNNN` / `base:NNNN` / `iteration_NNNN` / `exp_NNNN` 及变体拼写)、实验输出特征(`events.out.tfevents.*`、顶层 `wandb/` `mlruns/` `lightning_logs/`)、≥50MB blob、任何 `AGENTSPACE/` 内容泄漏进代码仓库。被阻断的实验产物移入本轮 iteration 的 `data/` 而非删除
- **commit 文本质量**: 标题=对实际改动的一句话描述 — 无实验/run 标识、无记账叙述。归属由 iteration readme 的宿主起始/结束 commit SHA 承担, 永不进入代码仓库
- **代码卫生(内置)**: 登记仓库内的代码、注释与 commit 文本默认遵循 agentspace-code-clean 规则。注释 MUST 禁止反馈驱动与缺失上下文残留、冗余复述、测试实例引用、过程叙述、机器标识与秘密。commit 标题与正文遵循文本规范。对既有代码/历史的清理仅在用户显式要求时按该 skill 的 CLEANUP 流程执行
- **事后审计**: `scripts/doctor.sh`(关键仓库登记一致性、近期 commit 纪律审计)加上 `/agentspace-doctor`, 报告违规 — 只报告, 绝不自动改写历史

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
skills/                           # 功能交付单元 — 跨平台可移植
├── agentspace/                   # 日常管理(自动触发, 带守卫)
├── agentspace-init/              # 初始化(仅显式)+ init 脚本 + 全部模板 assets
├── agentspace-init-light/        # 轻量初始化(仅显式)— 仅 plan 模块 + init 脚本 + light assets
├── agentspace-update/            # 更新/迁移(仅显式)+ 版本档案 + DEVELOPMENT.md
├── agentspace-doctor/            # 深度审计(仅显式)
├── agentspace-status/            # 状态工作台(仅显式)
├── agentspace-mode/              # 模式控制(仅显式)
├── agentspace-handoff/           # 会话交接(仅显式)
├── agentspace-exp/               # 实验记录 — 登记门 + 生命周期(触发器; 命令 /agentspace-exp)
├── agentspace-code-clean/        # 登记关键仓库的两级卫生 — SKILL.md 被动规则 + 仅显式 CLEANUP 流程
├── agentspace-parallel/          # 本地 PR-like 并行工作区(v1.7.0 起已弃用)
├── agentspace-better-exp/        # 实验设计讯问(场景触发)
└── agentspace-better-exp-report/ # 实验报告/作图写作规范(场景触发)
tests/  self-test.sh  verify-release.sh  rehearse-update.sh  new-version.sh  push-retry.sh   # 发布工具(仓库侧, 不随插件分发)
```

## 版本管理

每个插件版本在 `skills/agentspace-update/versions/` 下维护版本档案(`CHANGELOG.md` + `architecture.json`)。`/agentspace-update` 命令使用这些档案迁移工作区。只读的前置检查脚本先把关: 台账必须干净、是独立 git 仓库、且不比插件新, 否则不写入任何东西。确定性脚本随后替换插件管理的文件、同步 AGENTS.md 并校验结果。更新是原子的 — 任一步失败即回滚到更新前。默认保守模式在动任何文件之前确认计划。`--force` 只跳过这一步确认。

详见 `skills/agentspace-update/DEVELOPMENT.md`(英文)获取添加新版本的贡献指南。

## 版本历史

| 版本 | 日期 | 更新内容 |
| --- | --- | --- |
| v1.9.3 | 2026-12-03 | 文档文字整理 — 核心文档删除历史/过程残留, 拆分压缩的分号句; 活跃 skill 正文做同样审查; 已弃用的 parallel skill 不再要求每次收尾运行 doctor; 工作区 AGENTS.md 两版与两个模板同步调整(8a + 同步); code-clean 示例 IP 改为文档专用地址。无结构或行为变更 |
| v1.9.2 | 2026-12-03 | doctor 规则修正 — `status.sh` 与 `mode --standalone` 恢复在各自检查中运行 doctor; 工作区 AGENTS.md 两版不再把 doctor 写成固定步骤(收尾为两步, 深度审计显式); doctor skill 仅显式, 同时说明脚本可由 status/mode 调用; `t59` 固化这一分工 |
| v1.9.1 | 2026-12-03 | doctor 改为完全仅显式调用 — 收尾规则、`status.sh`、`mode --standalone` 与两个 init 脚本都不再运行它; 工作区 AGENTS.md 两版、doctor skill 与脚本报错文字均写明; 仅剩的脚本级调用在显式 `/agentspace-update` 事务内; `t59` 用标记脚本证明 status 与 mode 都不会触发它 |
| v1.9.0 | 2026-12-02 | 根 agent 文档沟通增强 — `/agentspace-init` 与 `/agentspace-init-light` 安装的项目根 `AGENTS.md` 以 `## 中文场景沟通` 及 `### 禁词表` 结尾(用户原文, 仅调整标题层级); 两版模板一致, 根模板预算提升到 6144 字节, `t58` 固化段落位置与两条 init 路径。既有工作区不改写(该文件在台账之外) |
| v1.8.3 | 2026-12-02 | 审计反馈修复包 — doctor 增加快照报告头(HEAD / 脏文件集哈希 / 时间)并按 owner 分组脏文件; 外部引用扫描跳过 `exp/exp_data/`、`data/` 与 `iterations/*/data/`, 新增 `--data-links` 按区域聚合绝对数据软链接; `complete-plan` 在仍有未关闭 iteration 时拒绝; `mode --list` 忽略空行; base-plan 与 register-module 流转补上提交提示; changelog 逐项列出反馈中的已采用 / 1.7-1.8 已覆盖 / 明确不采用 |
| v1.8.2 | 2026-12-02 | 技能分类与描述瘦身 — 14 个 skill 在 `skills/SKILL-TAXONOMY.md` 中明确为 **active**(仅显式, ≤256 字符, 采用 xskills 固定开头 `Explicit-only: invoked ONLY when …; never auto-triggered.` 加一行身份说明) 或 **passive**(agent 依据 ≤1024 字符的描述自动判断触发); passive 描述保留触发上下文; 已弃用的 `agentspace-parallel` 属于 active, 描述压成最小标签 `Explicit-only: deprecated — absolutely forbidden to use.`; `verify-release [17]` 与 `t56` 把开头与预算变成门禁; dogfood 发现并修复 `revise-iteration.sh` / doctor 的列错位。仅插件侧变更, 8a 更新两个工作区脚本, 用户内容不变 |
| v1.8.1 | 2026-12-02 | 生命周期实验修复包 — 1.6.1 → 1.8.1 文档链在保留模块上可执行（registry heading 回退）；索引链接改为文件相对并提供 normalize-index / fix-plan-index 迁移；update-verify 新增 --current 供升级后审计；修正规则获得合法的 revise-iteration 路径与三档边界；doctor 以提示报告内容链接/数据工件/plan 生命周期/notes Status/Current/索引一致性；notes 新增 Status/Supersedes/Current 与 notes-migrate / refresh-note-index；plan/run-log 表头与模板对齐；light edition 不能靠手建目录绕过；status、exp 报告语言与文档漂移修复 |
| v1.8.0 | 2026-12-01 | 历史知识修正 — 记录与可验证事实(代码/commit、`env.md`、当前索引)矛盾时, 发现即修正或删除, 用 `corrected:` 行写明证据并做里程碑提交; 不设关闭闸门。生效的 `plan/base/` 文件不改写(报告用户), plan 文档正文与用户规则需用户确认; doctor 对缺少证据后缀的修正行只做提示 |
| v1.7.4 | 2026-12-01 | 纯英文界面 — 除 `.zh-CN` 中文版外, 插件产出全部改为英文: 工作区脚本(注释、输出、错误、提交提示)、模板、入口视图与索引表、英文 skill 与命令、README 与 DEVELOPMENT; 用户自己写的工作区内容不翻译。结构层也改为英文(节名、表头、状态词、占位注释), 既有工作区用一次幂等的 `rename-schema` 动词迁移, 配永久的新旧映射表; `plan/base/` 保持不可变, 迁移后校验引用完整性; `.gitignore` 的管理区标记改为英文, `replace` 仍识别旧标记并原样保留用户区 |
| v1.7.3 | 2026-11-25 | 分类体系重划 — examples 与 tests 取消内置(可复用的配置与测试脚本归代码仓库), `env.md` 成为实验环境的唯一事实来源, data 与 utils 改为按需模块(`optional-module.sh enable|disable`), 登记实验的配置归位到 `exp/exp_spec/`; 迁移全程可追溯(引用普查、新旧路径映射表、新增 `seed` / `retire-module` 两个动词、更新后断链零增量与退役路径引用清零、基准计划不改写), 有内容的旧模块原样保留并登记为工作区模块而非删除; 模块节改为"东西放哪"的决策表, iteration readme 模板新增运行记录表与 `data/runs/r<N>/`, doctor 新增只报告的组织提示 |
| v1.7.2 | 2026-11-25 | 工作区 AGENTS.md 全家改写为英文并精简(完整版 18332 → 12070 字节, 轻量版 10251 → 8382; 规则一条不少), 并经首次启用的 `sync-agents-md` 迁移(托管节标题别名把添加行带进改名后的节; 用户自有节里插件的指引与占位注释随资产更新、工作区自己写的行保留; 一行同步指令以可重复的 `--baseline` 同时覆盖两种 edition; 自 v1.7.1 起每个档案携带两份 AGENTS.md 资产); light 工作区扩展路径补全(最新版的 light 工作区也能扩展, 链条无同步指令时由扩展同步完成, `expand-light` 补齐迭代索引且不把被忽略目录列入提交清单, 校验拒绝残留的 light 标记); 常驻上下文瘦身(日常 skill 118 → 69 行, 描述合计 7714 → 5252 字符, 新增体量门禁); 里程碑提交逐路径暂存; 八处内联表格行改写合并为 `as_set_row_cells`(产出逐字节不变); 门禁: 全 skill 规则词与命令对齐、追加块与模板一致、快照对; 演练用旧版本自己的 init 在预埋标记行的工作区上执行并新增 light → full 路径; 新增 t45 / t46 |
| v1.7.1 | 2026-11-25 | 更新流程安全加固 — 四个插件侧脚本承接确定性步骤(只读把关的 `update-preflight.sh`、负责托管文件替换/搬迁/回滚/AGENTS.md 同步的 `update-assets.sh`、`update-verify.sh`、显式根路径的 `update-version.sh`); 更新是原子的: 拒绝发生在计划确认阶段, 任一步失败即回滚到更新前; 降级、脏台账、没有自己 git 仓库的台账、托管目标是符号链接、版本链有缺口, 都在写入任何东西之前阻断; `.gitignore` 分为插件管理区与规则在更新后保留的工作区自定区; AGENTS.md 迁移改为基线整体同步(自后续版本起启用); 更新 skill 中英完全对齐; 新增 t42/t43/t44 回归 |
| v1.7.0 | 2026-11-25 | agentspace-parallel 弃用(保留, 只修缺陷) — 多 plan 并行默认走宿主 agent 的原生 worktree 能力; 该 skill 仅在用户明确要求、或原生 worktree 不适用时使用(agent 附理由提议一次, 用户确认); 工作区 AGENTS.md 并行工作区约定补原生 worktree 默认规则(worktree 会话经携带 AGENTSPACE/ 的项目根路径调用台账脚本与 commit 门; 合回 = 一个 plan 每仓库恰好一个 squash commit, 先吸收主线并复测); skill 中英双语 description 与正文带弃用闸门, plan/iteration 模板不再指向该 skill; 脚本零改动, 泳道机制(parallel-workspace.sh、doctor [15] 泳道审计、status 泳道折叠)保留; 新增 t41 回归 |
| v1.6.1 | 2026-09-24 | exp 目标分组 — 一个 exp = 一个大目标下的一组实验轮次: 只有大目标走登记门, 后续轮次(新参数轮/补测/增量结果)经手册新增的"轮次"节归并进行中 exp(配置按轮命名、数据按轮建目录), 无需再次确认; 已关闭 exp 经新增 reopen-exp.sh 重开(done→doing, 此前结论留痕"日志"节, 完成快照清空); complete-exp 收紧为目标有结论时才关闭; 修复 as_remove_row_section 对含括号节名静默不匹配; 双语 skill/资产 AGENTS.md/README 同步, 新增 t40 回归, t13/t39/发布门扩展 |
| v1.6.0 | 2026-09-13 | 新增 skill agentspace-init-light + 命令 /agentspace-init-light — 仅 plan 模块的轻量工作区(plan.md + plan/ 含基准计划生命周期; scripts/templates 整套与 init 同源共享); 模块流转脚本经新的 lib.sh as_require_module 守卫拒绝并提示扩展路径; complete-plan 在 notes 模块缺席时适配收尾提示; update 流新增 light→full 扩展契约(走 changelog 链前先从规范资产扩展); 发布门新增 [15] init-light 资产契约检查 |
| v1.5.3 | 2026-09-12 | 文件评审驱动的 code-clean 规则硬化 — 注释必须自洽于改动后的代码(禁反馈驱动与缺失上下文, 改动前的代码属于缺失上下文); 四类分级单条拆为逐条 MUST; 过程叙述由 WARN 升 MUST; 新增 MUST 禁机器指纹(IP/主机名/用户路径)与秘密; 注释规则明确同样约束 commit 文本; SKILL description 去举例、改为必读本文 |
| v1.5.2 | 2026-09-11 | 实测反馈的并行原语 — `new-plan.sh --claim NNNN` 为并发泳道原子占用指定 id; commit 门把注册仓库的泳道 worktree 经主检出识别为同一仓库(无需逐 worktree 登记); `parallel-workspace.sh --worktree` 按规范布局建泳道(幂等、复用保留分支); `--recv` 不再回显自己的广播; doctor [0] 在台账有脏文件时点名活跃泳道 |
| v1.5.1 | 2026-09-11 | 门控判据修复(百轮实战反馈) — 结果门按节内容而非模板注释判断; 七个流转脚本打印里程碑提交的精确路径; commit 门拒空暂存并新增 `--commit`(提交消息与过门逐字节一致); handoff consume 先输出快照再销毁 |
| v1.5.0 | 2026-09-10 | 基准计划 — `plan/base/` 下的不可变方向锚点(独立 base:NNNN 计数、plan 索引 Base 节、派生 plan `--base NNNN` 归属); 三个生命周期脚本 + 校验和钉定的激活冻结 + doctor [17] 不可变审计 + commit 门禁 base id; 第 13 个 skill agentspace-base-plan 持有用户审核流(草稿写好 → 结束会话 → 用户在文件上评论) |
| v1.4.0 | 2026-09-09 | agentspace-code-clean 双层化 — SKILL.md 被动规则层(默认加载; 融合 x-code-clean 注释分级与 x-better-commit commit 文本规则的并集)+ 仅显式的主动层 CLEANUP.md(范围规则、分级应用、先报告后确认、commit 改写、历史重建安全); 代码卫生成为 AGENTS.md 内置规则; changelog 与 README 按融合后 commit 文本规则聚焦 |
| v1.3.1 | 2026-09-09 | 新增 `/agentspace-exp` 命令 + 触发器 skill(实验记录登记门与生命周期; 设计/报告委托两个 better-exp skill); better-exp-report 文字规范从英文白名单改为社区默认判据; 双 README 重写为单行式 skill 与版本摘要; 发布门 description 上限收紧到 1000 字符 |
| v1.3.0 | 2026-09-08 | 实验记录(exp 模块)— 主动登记、todo/doing/done 手册生命周期(三脚本)、配置强制入 `examples/exp_spec/`、全量记录本机存 `exp_data/`、commit 门禁 exp id、doctor [16] 一致性, 新增 agentspace-better-exp 与 agentspace-better-exp-report 双 skill |
| v1.2.5 | 2026-09-08 | agentspace-code-clean 英文 description 1094→890 字符, 适应宿主 1024 字符上限; 触发关键内容全保留 |
| v1.2.4 | 2026-09-08 | 前置 YAML 热修 — 三份 description 含冒号+空格序列, PyYAML 宿主加载失败; 发布门新增真实 YAML 解析检查 |
| v1.2.3 | 2026-09-08 | parallel-workspace.sh 三修 — GNU date 回退(Linux 上 stale 接管生效)、尾随反斜杠硬拒(exit 3)、幂等 `--merge` 重写 MERGELOCK(stale 窗自最后活动起算) |
| v1.2.2 | 2026-09-08 | as_lock 三加固 — 获取等待上限、mkdir 后立即写占位 pid、pid 复用 mtime 宽限(常量可 env 预置) |
| v1.2.1 | 2026-09-07 | new-plan slug 硬校验 — 不合规标题在任何写入前拒绝且不消耗 id |
| v1.2.0 | 2026-09-07 | 协同 agent workspace — parallel-workspace.sh 共享 plan 状态表 + 异步便签、单文件锁、独占 merge 槽 + 15 分钟 stale 接管 |
| v1.1.0 | 2026-09-07 | AGENTS.md 用户规则节 + 两条纪律 MUST; commit 门只报告的扩网候选; doctor `--major` 块 6/7(notes 质量、跨 plan 冲突); code-clean 批量注释审查 |
| v1.0.1 | 2026-09-05 | agentspace-parallel 行为修正 — 改动面交集不阻塞准入, 唯一阻塞点钉在合回(§7h) |
| v1.0.0 | 2026-09-05 | 新 skill agentspace-parallel — 本地 PR-like 并行工作区(按 plan 泳道、CAS squash 合回); plan/iteration 创建脚本锁先于 id 竞态修复 |
| v0.6.4 | 2026-09-01 | commit 门记账 id 禁令扩展到新增 diff 行; skill 更名 agentspace-code-clean; 发布工具自食防护 |
| v0.6.3 | 2026-08-19 | 新增 Kimi 兼容清单(`kimi.plugin.json`)并纳入三清单版本同步与发布校验; 共享 skill description、正文、工作区 assets 与命令行为保持不变 |
| v0.6.2 | 2026-08-16 | 新增 Codex 强制插件清单与发布校验; 共享 skill description、正文、工作区 assets 与命令行为保持不变 |
| v0.6.1 | 2026-08-15 | commit 文本质量: 门 + doctor 空标题规则(lib.sh 单源)+ agentspace-commit 质量 rubric(标题=一句话改动描述, 无实验/run 标识, 标题/正文须与 diff 相关)+ doctor 三维 commit 审计 |
| v0.6.0 | 2026-08-15 | commit 规范: 关键代码仓库登记处(.agentspace-repos + repos.sh, 登记须用户确认)+ agentspace-commit skill + commit-check.sh 门 + doctor 登记一致性与 commit 事后审计 + status 关键代码仓库分区 + init 登记步骤 + standalone 白名单豁免 |
| v0.5.3 | 2026-08-11 | status 近期动态四分区分层(主线软槽 / 宿主代码提交 / 工作区事件 / 台账)+ 会话入口"最近关闭"锚点 + `/agentspace-status` 版本闸门 + 三方验证修复 |
| v0.5.2 | 2026-08-07 | `/agentspace-mode` 命令: 工作区模式控制(默认 hybrid / standalone)+ 外部依赖白名单(.agentspace-whitelist, 大文件 ≥1G 自动豁免、小文件须用户显式确认)+ doctor standalone 外部引用检查(minor 面, --fix 只自动白名单大文件)+ AGENTS.md 模式标记块 |
| v0.5.1 | 2026-08-06 | 风险审计修复: complete-plan ENVIRON+shield、doctor 守卫/id 归一化/latest FIX 门控、handoff consume 双匹配、update-version 原子写、python 3.6 兼容、索引追加原子化 + 回归测试 + 脚本模式纪律 + status 近期动态事件流+提交摘要 |
| v0.5.0 | 2026-08-06 | status 工作台: `/agentspace-status` 命令 + skill(硬脚本聚合、严格模板、子代理项目段落)+ status.sh 重写(总览/版本环境/推进总览转义感知/近期动态 10 条/软告警形状校验/handoff)+ `\|` 转义感知修复(close-iteration index 改写、as_row_cell)+ zh-CN 文档同步(示例数字、两段式验证闸门)+ 架构 subsections 补全 + 回归测试 |
| v0.4.1 | 2026-08-05 | handoff doctor 审计(残留一致性、过时)+ status 摘要 + cleanup 批量(--list \| 修复、close 自动 diff、doctor 登记一致性检查、--keep 标记)+ 风险审计修复 + bash 生态硬化(环境闸门、LC_ALL=C)+ 升级链 GAP 修复 + 全链重放回归测试 |
| v0.4.0 | 2026-08-05 | handoff 模块(一次性会话交接: produce/consume)+ 命令统一为 `/agentspace-*` 前缀(破坏性) |
| v0.3.3 | 2026-08-05 | 24h review 加固: 原子写补全、update-version 锚点 legacy 化、`--fix` 标题容错 + 失败可见 |
| v0.3.2 | 2026-08-05 | 教训提炼升级为 MUST; 更新迁移台账(逐项 已应用/跳过) |
| v0.3.1 | 2026-08-05 | doctor 链接级回链 + 版本元数据检查; ID 并集扫描; update-version cwd 修复; status 推进总览; init 自检 |
| v0.3.0 | 2026-08-04 | `/agentspace-doctor` 深度健康检查(确定性核心 + 逐文件审查 + 跨历史审计, 分级 `--fix`) |
| v0.2.12 | 2026-08-04 | notes↔iteration 回链纪律 |
| v0.2.11 | 2026-08-04 | 更新流程加固(skill 文本) |
| v0.2.10 | 2026-08-02 | 外部审计修复版(5 项发现) |
| v0.2.9 | 2026-08-02 | 日常 skill 精简; 中文 skill 修复 |
| v0.2.8 | 2026-08-02 | iteration readme 自动记录宿主起始/结束 commit |
| v0.2.7 | 2026-08-02 | 知识提炼流程(SHOULD); notes 增加标签列 |
| v0.2.6 | 2026-08-02 | doctor 续接块新鲜度 + 占位符漂移检查 |
| v0.2.5 | 2026-08-02 | 收尾协议 + 结果节质量闸门 + MUST 规则分级 |
| v0.2.4 | 2026-08-02 | 修复 v0.2.3 模板回归(重复节) |
| v0.2.3 | 2026-08-02 | iteration 重新定义为代码/状态变更步骤; 模板改 代码变更 |
| v0.2.2 | 2026-08-02 | 脚本改英文; 修复 CJK slug 截断 |
| v0.2.1 | 2026-08-02 | data + examples 模块 |
| v0.2.0 | 2026-07-31 | skill 以英文为主; `/agentspace-update` 变更日志驱动迁移 |
| v0.1.0 | 2026-07-31 | 初始版本: plan + iteration 双主线、入口视图、scripts 独占索引 |

各版本详细变更与迁移指引见 `skills/agentspace-update/versions/`。

## License

MIT
