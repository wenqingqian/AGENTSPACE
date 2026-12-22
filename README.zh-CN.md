# AGENTSPACE

[English documentation](README.md)

跨平台插件，为实验和迭代型项目提供由 git 管理的 agent 工作区。它把计划、改动、测量结果和经验教训保存在代码仓库之外的独立记录中。

工作方式：

- **交付** — 每项功能都是 `skills/` 下的 agent skill。ZCode 额外提供轻量的 `/agentspace-*` 命令包装。
- **完整工作区** — `/agentspace-init`（或无命令平台上的 `agentspace-init` skill）创建独立的 `AGENTSPACE/` git 仓库和根目录 `AGENTS.md`。完整工作区包含 plan 包、iterations、notes、env、handoff 和项目模块登记。
- **轻量工作区** — `/agentspace-init-light` 只创建 plan 模块，之后可用 `/agentspace-update` 扩展。
- **日常维护** — agent 在涉及 plan、实验、代码改动或 iteration 的会话中维护状态，并在里程碑提交。

轻量工作区部署完整的 `scripts/` 和 `templates/`，但只启用 plan 模块：

- **模块** — `plan.md` + `plan/`，`todo/` 与 `done/` 下是 `dev-plan` 与 `exp-plan` 包。
- **拒绝** — iterations、register、handoff 等模块脚本会说明需要先扩展。
- **扩展** — `/agentspace-update` 扩展成完整工作区，并保留 plan 包和用户内容。

## 核心概念

- **工作区就是独立记录库。** `AGENTSPACE/` 是项目内的独立 git 仓库。
- **一个 plan 是一个固定路径的包。** 每个 plan 永久位于 `plan/NNNN-slug/`（`dev-plan`、`exp-plan` 或 `research-plan`），必需文件为 `plan.md`、`progress.md`、`content_index.md`，并带固定分类的 `content/` 目录；状态与父子关系记录在 `plan/index.md`。
- **两种 plan，同一生命周期。** `dev-plan` 用于功能、修复、重构和结构改动；`exp-plan` 表示一个实验目标，记录假设、判定规则和轮次。plan id 全局递增且不复用。
- **`plan.md` 是用户所有的约定。** 它记录目标、背景、范围、约束、验收标准和对应类型的方案意图。`start-plan.sh` 校验包并固定 `plan.md` 的 SHA-256；启动后 agent 不自动修改它。只有用户明确指出 plan 与章节后，才通过 `revise-plan.sh` 修改，并写入 `revisions.md`。
- **`progress.md` 是执行记录。** agent 维护当前状态、任务或轮次、阻塞、拟议修改、验证证据、相关 iteration、结果和只追加日志。发现约定问题时，agent 在 `Proposed contract changes` 中提出并报告用户。
- **模板控制结构。** `plan.md`、`progress.md`、`content_index.md`、`design.md`、`research.md`、`report.md`、`revisions.md` 是允许的文档类型，标题与表格列固定。`scripts/plan-check.py` 校验结构、验收追踪、内容登记和完成证据；不允许任意根目录 Markdown 或自造内容分类。
- **内容必须分类并登记。** `content/` 根层只放目录：`config`、`examples`、`research`、`reports` 和只存本机的 `runs`。`content_index.md` 记录每个逻辑文件或 bundle 的用途、来源、写入者、Git 策略和状态。可复用配置与测试代码仍归代码仓库。
- **Plan → Iteration 严格一对多。** iteration 是活动 plan 内的一次代码或状态变化，关联写入该 plan 的 `progress.md`，绝不修改 `plan.md`。
- **入口是视图，文件系统是事实来源。** `plan.md` 只显示 Todo 与最近 10 条 Done，完整历史在 `plan/index.md`；iterations 同理。视图和索引只由脚本维护。
- **模块决定内容位置。** plan、iterations、notes、env、handoff 默认创建；`data/` 与 `utils/` 按需启用；项目自定义模块由 `<name>.md` + `<name>/` 组成，并在 `register.md` 登记。
- **创建前先确认。** plan 与 iteration 只在用户同意后创建；简单改动不建。
- **本机数据保持本机。** `iteration_NNNN/data/`、共享 `data/` 和每个 plan 的 `content/runs/` 默认 gitignore。
- **两种模式。** hybrid 默认允许引用 `AGENTSPACE/` 外的数据与脚本；standalone 要求这些内容在工作区内或显式豁免。用 `/agentspace-mode` 切换。
- **里程碑提交。** plan 创建/启动/修订/完成、iteration 开关、模块登记、note、环境变化或更新后，都会提交工作区并告知用户。
- **关键代码仓库也受提交检查约束。** 登记仓库必须通过 `commit-check.sh`，避免记录编号和实验产物进入代码提交。

## 工作区结构

```text
<project>/
├── AGENTS.md                    # 根目录引导：项目背景、环境、关键仓库与读取规则
├── worktrees/  .locks/          # 原生 worktree 与根目录协作锁
└── AGENTSPACE/                  # 独立 git 仓库
    ├── AGENTS.md                # 核心规则
    ├── plan.md                  # 脚本维护的入口：Todo 与最近 10 条 Done
    ├── plan/
    │   ├── index.md             # 完整 plan 索引、状态与固定哈希
    │   ├── todo/
    │   │   └── 0007-slug/
    │   │       ├── plan.md              # 必需的只读约定
    │   │       ├── progress.md          # 必需的执行状态与日志
    │   │       ├── content_index.md     # 必需的内容清单
    │   │       ├── content/{config,examples,research,reports,runs}/
    │   │       └── design.md|research.md|report.md|revisions.md  # 可选白名单文档
    │   └── done/                # 完成后移入，约定内容保持不变
    ├── iterations.md
    ├── iterations/{index.md, latest→, iteration_NNNN/{readme.md, data/}}
    ├── env.md
    ├── notes.md + notes/
    ├── register.md
    ├── handoff/
    ├── scripts/ templates/      # 插件维护，不手工修改
    └── .agentspace-*            # 模式、仓库登记、版本与架构信息
```

## Plan 包生命周期

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" [--kind dev|exp] [--claim NNNN]
AGENTSPACE/scripts/start-plan.sh <id>
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/revise-plan.sh <id> --section "<heading>" --instruction "<user instruction>" --content-file <path>
AGENTSPACE/scripts/complete-plan.sh <id> <done|failed|abandoned> "one-line result"
```

1. `new-plan.sh` 按 schema 创建 plan 包和内容目录。
2. agent 按模板填写 `plan.md`、`progress.md` 与 `content_index.md`。
3. `start-plan.sh` 校验并固定 `plan.md` 的 SHA-256。
4. 执行过程写入 `progress.md`；代码改动使用 iteration，实验运行使用 Rounds 和 `content/`。
5. `complete-plan.sh` 校验验收证据、内容登记、报告要求和约定完整性，然后原地关闭计划包（更新 `plan/index.md` 中的状态）。

`plan.md` 不会被静默改写。发现约定问题时，agent 只能在 `progress.md` 的 `Proposed contract changes` 中提出并报告用户。只有用户明确指出 plan 与章节后，才能由 `revise-plan.sh` 修改该节并写入修订记录。

## 命令与 skills

显式流程使用轻量命令：`/agentspace-plan`、`/agentspace-init`、`/agentspace-init-light`、`/agentspace-update`、`/agentspace-doctor`、`/agentspace-status`、`/agentspace-mode`、`/agentspace-handoff-produce` 和 `/agentspace-handoff-consume`。无命令的平台（或直接点名 skill 时）按名称调用对应 skill。

**创建计划只有一个显式入口：`/agentspace-plan`（`agentspace-plan` skill）。** 它按目标创建 `dev-plan`（工程开发）、`exp-plan`（单一实验假设目标）或 `research-plan`（带预算包络、结合实验与工程修复的科研总计划），与你确认目标和类型后填写模板并固定 `plan.md`。仅仅安装或使用插件绝不会自动建计划：日常 `agentspace` skill 只管理已有计划、迭代和笔记；`agentspace-better-exp` 只做实验设计提问并把确认后的设计交给 `agentspace-plan`。当你批准并启动一个 `research-plan` 预算包络后，其中的子计划由该父科研循环自主创建与关闭（见 `AGENTSPACE/rule/research.md`），遇到预算耗尽或机器故障等硬中断即停（机器故障只报告，绝不自行修复宿主机）。

`agentspace-better-exp-report` 指导受控报告与图表；`agentspace-code-clean` 提供默认代码卫生规则和显式清理流程；并行代码改动使用宿主原生的 worktree 能力。

## 安全与检查

- **约定完整性** — `plan/index.md` 固定 `plan.md` 的哈希；doctor 发现不一致只报告，绝不修复。
- **模板校验** — `plan-check.py` 检查 frontmatter、标题、表格、状态、验收覆盖、任务/轮次追踪、内容登记和完成证据。
- **视图只由脚本维护** — `plan.md`、`plan/index.md`、`iterations.md`、`iterations/index.md`、`notes.md` 与模块登记表均由脚本维护。
- **提交检查** — `commit-check.sh` 阻止记录编号、实验输出特征、大文件与 `AGENTSPACE/` 内容进入登记的代码仓库。
- **更新安全** — 更新由只读预检、回滚标签、确定性文件替换与结果校验组成。2.0 明确拒绝从 1.x 工作区原地升级；另有显式的接续迁移工具可把 1.x 未完成工作导入 v2 并完整备份历史。

## 插件结构

```text
commands/                         # 委托给 skills 的命令包装
skills/
├── agentspace/
├── agentspace-init/
├── agentspace-init-light/
├── agentspace-update/
├── agentspace-doctor/
├── agentspace-status/
├── agentspace-mode/
├── agentspace-handoff/
├── agentspace-plan/
├── agentspace-code-clean/
├── agentspace-better-exp/
└── agentspace-better-exp-report/
tests/ self-test.sh verify-release.sh rehearse-update.sh new-version.sh
benchmark/
```

## 生命周期钩子（Hooks）

插件自带可选的轻量生命周期钩子，不改动各宿主的用户级全局配置文件。钩子只是辅助提醒，规则本身写在 `AGENTSPACE/AGENTS.md` 与 `AGENTSPACE/rule/` 中并由工作区脚本检查，关闭钩子也能正常使用全部规则（`~/.kimi-code/config.toml`、Codex 或 ZCode 的用户钩子文件均保持不变）：

- **PreToolUse（工具调用前）** — 阻止直接编辑由脚本维护的工作区文件（`AGENTSPACE/plan.md`、`plan/index.md`、`iterations.md`、`iterations/index.md`、`notes.md`、`register.md`），以及已启动或已完成计划包里的 `plan.md`，并提示改用脚本或 `progress.md`。计划启动前的草稿 `plan.md` 和 `progress.md` 仍可正常编辑。另外，在已登记的代码仓库里绕过 `commit-check.sh` 直接执行 `git commit` 也会被拦下；台账自身的提交和未登记的仓库不受影响。
- **SessionStart（会话启动/恢复/上下文压缩后）** — 在 `startup`、`resume` 和 `compact` 三种时机注入一张简短的当前运行卡（不超过 1,200 字符），包含进行中的计划、当前进度、下一项未完成任务、宿主仓库分支与短提交号，以及台账是否有未提交改动。上下文压缩后会重新注入当前状态卡。工作区内没有 `AGENTSPACE/` 台账时不会注入。
- **Stop（回合结束时）** — 当回合即将结束而 `AGENTSPACE/` 台账还有未提交文件时，给出一次性温和提醒。钩子自己绝不执行提交或修改文件：只发送一条提醒，请 agent 按具体路径提交由 agent 维护的文件（`progress.md`、笔记、`env.md`），或者简短说明为何有意保留未提交。同一会话内对同一未变状态不会提醒第二次；由提醒触发的续跑（`stop_hook_active` 为真）直接放行；没有 `AGENTSPACE/` 台账时不触发。
- **各宿主的挂载方式**：
  - Kimi Code：写在 `kimi.plugin.json` 的 `hooks` 数组里，插件启用时生效（更新插件后需重新加载或重启会话）。
  - ZCode：写在插件的 `hooks/hooks.json` 中，插件启用时自动启用钩子运行器。
  - Codex：写在 `.codex-plugin/plugin.json` 的 `hooks` 字段中。Codex 对尚未信任其哈希的插件钩子会暂时跳过：请在 Codex 中查看并批准本插件的钩子后再使用。批准前钩子只是不执行，不影响正常会话。
- **关闭钩子（`--no-hooks` 方式）** — 以下任一种方式都能立即停用钩子（不拦截也不注入）：
  - 初始化时关闭：运行 `init-agentspace.sh --no-hooks` 或 `init-agentspace-light.sh --no-hooks`（会在台账首次提交前创建空的 `AGENTSPACE/.agentspace-hooks-off` 标记文件）。
  - 对已有工作区临时关闭：在 `AGENTSPACE/` 下新建一个空的 `.agentspace-hooks-off` 文件即可；删掉该文件即恢复启用。
  - 用环境变量关闭：设置 `AGENTSPACE_NO_HOOKS=1`。
- 钩子脚本自身出错时会默认放行，不会卡死工作；钩子只是辅助保护，不能替代人工确认。

## 版本管理

- 每个版本在 `skills/agentspace-update/versions/` 下保存 `CHANGELOG.md` 和 `architecture.json`。
- 更新使用只读预检、确定性文件替换、结果校验与回滚标签。
- **v2.0 是全新结构，但 1.x 工作可以接续。** 更新流程会在写入前明确拒绝 1.x → 2.x 原地升级。要继续使用旧台账时，可运行接续工具 `skills/agentspace-update/scripts/v1-to-v2.sh <PROJECT_ROOT>`：先用 `--dry-run` 预览，经你确认后再以 `--in-place` 或 `--export <NEW_PARENT>` 把未完成 plan、进行中的实验目标、未关闭 iteration 与有来源的笔记转为 v2 结构；迁移会打上 `pre-v2-migration` git 标签并生成外部 `git bundle --all` 全量备份，且通过 doctor 0 问题检查。已完成的旧计划、base plan 等历史记录仍可从该标签与备份中读取。
- 默认保守模式在写入前确认计划；`--force` 只跳过这一步确认。

## 版本历史

以下条目聚焦**用户可感知的变化**：新模块/命令/skill 的增减、工作区使用方式与协作规则的调整。内部脚本、哈希校验与后台调度细节均不展开，仅归为「后台机制优化」；各版本完整变更与迁移步骤见对应的 `CHANGELOG.md`。

- **v2.5.1**（2026-12-23）
  - **修复** — `SKILL-TAXONOMY.md` 移出 `skills/` 目录，宿主不会再把它误识别成一个额外 skill；发布检查与回归测试同时禁止在 `skills/` 根目录放散 Markdown 文件。
  - **新增** — 显式 `agentspace-plan` skill 与 `/agentspace-plan` 命令作为唯一建计划入口，统一创建 `dev-plan`、`exp-plan` 与 `research-plan`。日常 `agentspace` 和 `agentspace-better-exp` 不再自行建计划，普通任务使用插件不会被带着误触发建计划。

- **v2.5.0**（2026-12-23）
  - **新增** — 预算包络内的科研总计划（`research-plan`）：新增顶层 `research-plan` 计划类型，把实验验证与必要的代码开发放在同一个用户一次批准的预算包络内自主推进，自动创建并完成子实验计划（`exp-plan`）和子开发计划（`dev-plan`），不再因中途写代码而暂停等待确认；由科研总计划创建的子计划只能由该科研总计划的循环处理。
  - **新增** — 更可靠的自动试次与防作弊机制：锁定评测文件哈希（`eval_surface`）、由脚本代为执行试次并从日志读取真实指标、拒绝重复运行已失败配置、未达标时回滚代码但完整保留实验记录；支持按随机种子配对并计算置信区间的采纳建议；在预算耗尽、机器故障（只报告不修复，禁止自行重启或改动宿主机，容器内显式授权时除外）、评测文件被改动无法恢复或人工放置停止标记时立即停止自治。
  - **调整** — 计划目录改为固定扁平路径（`AGENTSPACE/plan/NNNN-slug/`）：关闭计划不再在 `plan/todo` 与 `plan/done` 之间搬目录。`AGENTSPACE/plan/index.md` 成为状态与父子关系的唯一真值来源，根目录 `plan.md` 是由脚本生成的树形视图。从 v2.4 升级时会自动把已有计划迁入新布局，且不改动任何已锁定 `plan.md` 的内容。

- **v2.4.0**（2026-12-23）
  - **新增** — 已验证记忆准入与笔记生命周期：`notes.md` 和 `as.py recall`（支持中英文的 BM25 关键词检索）默认只提供已验证的 `active` 笔记，并新增 `new-note`、`verify-note`、`supersede-note`、`retract-note`、`list-notes`、`note-check` 生命周期命令。声明了依赖代码路径（`Scope`）的笔记，在这些路径后续提交变更后自动退出默认可信视图；同一 `Topic` 下两条冲突的 active 笔记会被同时暂扣，直到显式解决。
  - **调整** — 被取代、撤回或未验证的笔记保留在磁盘上供追溯（带醒目的状态横幅与替代笔记链接），不再进入默认索引与默认检索，也不被脚本硬删除。缺少验证元数据的老笔记迁移后默认为 `unverified`，需经核查并执行 `verify-note` 后才重新进入默认视图。日常检索经验优先用 `recall` 而不是直接 grep `notes/`，doctor 的 `--fix` 也不会再把被排除的笔记塞回索引。

- **v2.3.1**（2026-12-23）
  - **新增** — 仓库评测用的 Benchmark v2（不改变已安装用户工作区）：新增四类评测轨道（跨会话状态恢复精度、预算内实验循环与失败记忆复用、并行崩溃/超时下的账本一致性、日志注入与结果真实性约束的一票否决），新增 24 个任务并保留原有 12 个任务不动；支持三种模型对照臂（裸跑、仅脚本关钩子、完整包）与参考对照臂、`pass^k` 可靠性与置信区间、`git bundle` 台账历史归档，以及无需调用模型的离线任务自检。
  - **修复** — 当 `AGENTSPACE/.git` 不存在时，工作区状态展示不再把外层代码仓库误当成台账仓库。

- **v2.3.0**（2026-12-22）
  - **新增** — 每个计划一份结构化运行账本（`runs.jsonl`）：每轮运行可追加一条进入 git 的紧凑记录，包含状态（`keep` / `discard` / `crash` / `timeout` / `invalid`）、指标、配置哈希、代码提交号与产物哈希；大日志仍留在仅本地的 `content/runs/` 目录里。
  - **新增** — `as.py` 运行查询与视图命令：`record-run` 在锁保护下追加记录并自动更新实验计划的 `Rounds` 表（传 `--no-render` 可保留原表格不动）；另有 `list-runs`、`compare-runs`、`check-decision` 和 `render-rounds` 用于查询和渲染历史（`check-decision` 只给建议，决定仍由人来做）。

- **v2.2.1**（2026-12-22）
  - **新增** — 统一的 Python 脚本核心（`as.py`）：启动计划、添加计划文档、注册模块和修订迭代摘要改由同一个 Python 核心执行，原有命令名和参数完全不变。
  - **新增** — 支持 `as.py list-plans --json`，用结构化 JSON 输出各计划的状态与标题，方便脚本读取。

- **v2.2.0**（2026-12-22）
  - **移除** — 已弃用的 `agentspace-parallel` skill 及其配套的工作区协作脚本：并行开发统一使用宿主 agent 自带的原生 worktree 功能，合并时每个代码仓库压成一个提交；工作区规则里不再保留手动创建锁目录的旧约定（脚本内部的并发锁仍由脚本自动处理）。

- **v2.1.3**（2026-12-22）
  - **新增** — 工作区规则文件 `AGENTSPACE/rule/`：各模块详细操作规则和中文沟通规则放在五个规则文件里，初始化时直接生成在台账目录内，后续升级自动刷新。
  - **变更** — 精简工作区规则入口并附规则索引：`AGENTSPACE/AGENTS.md` 保留全部硬性规则并以紧凑形式书写，用明确的「何时读取」触发说明链接到 `AGENTSPACE/rule/` 下对应文件。规则加载和检查不依赖各宿主钩子；新建项目根目录 `AGENTS.md` 不再附带中文措辞规则节（已有根文件不被更新改动）。

- **v2.1.2**（2026-12-22）
  - **新增** — 三平台 Stop 结束钩子：回合即将结束而台账还有未提交文件时，给出一次性温和提醒，请 agent 按具体路径提交或由它说明保留原因；钩子自身绝不提交文件，同一未变状态不会重复提醒。
  - **新增** — 上下文压缩（`compact`）后也会重新注入简短的当前运行卡（以宿主实际发出的该事件为准）。

- **v2.1.1**（2026-12-22）
  - **变更** — 日常进展统一写在 `progress.md` 一处：迭代记录只保留代码变更锚点（目标、涉及文件、代码仓库起止提交号、结论），关闭迭代时自动把结果追加回计划的 `progress.md`。代码改动通过起止提交号区间查看，不再生成会被 git 忽略而漏记的补丁文件。
  - **变更** — 计划运行产物统一放在该计划包的 `content/runs/r<N>/` 目录（仅本地保留，在内容清单中登记目录项）；新建迭代不再创建空的 `data/` 目录。
  - **新增** — 计划、迭代和模块的状态变更现在会自动在台账自己的 git 仓库内提交，不会混入无关改动；传 `--no-commit` 或设置 `AGENTSPACE_NO_AUTO_COMMIT=1` 可改回手动提交。另修复长标题在长度截断处留下连字符导致建计划报错的问题。

- **v2.1.0**（2026-12-22）
  - **新增** — 三平台插件生命周期钩子：防止 agent 直接改坏由脚本维护的台账视图和已启动/已完成的计划目标，拦下已登记代码仓库里绕过提交检查的直接提交，并在会话开始或恢复时注入简短的当前运行卡。
  - **新增** — 灵活的关闭方式：初始化时支持 `--no-hooks` 直接停用；在 `AGENTSPACE/` 放入 `.agentspace-hooks-off` 标记文件可按工作区开关钩子；也支持 `AGENTSPACE_NO_HOOKS=1` 环境变量。不改动宿主全局钩子配置。

- **v2.0.1**（2026-12-22）
  - **新增** — 官方 1.x → 2.x 接续迁移工具：可预览并把未完成的计划、开放实验目标、进行中的迭代和有来源的笔记导入 v2 布局，同时以 git 标签与 bundle 备份保留完整历史，旧完成记录仍可随时查阅。
  - **修复** — 新建实验计划可直接启动，不再被迫编造轮次或验收行；小写单词 `todo` 和 macOS `.DS_Store` 文件不再触发误报。
  - **修复** — 计划目标合同修订仅限进行中的计划并在落盘前校验（非法修订完整回滚，已关闭计划只读保护），收尾规则与实际进度章节保持一致。
  - **修复** — Kimi 插件清单补齐斜杠命令注册，安装后可直接使用插件自带命令。

- **v2.0.0**（2026-12-22）
  - **新增** — Plan 包模式与双类型支持：一个 plan 从单个文件升级为结构化目录包（目标约定、执行记录、配套资料），并区分开发计划（`dev-plan`）与实验计划（`exp-plan`）。
  - **变更** — Plan 目标锁定与受控修订：plan 启动后，目标与验收标准默认锁定，agent 不再自行改写，日常进展只写入执行记录；确需调整时，必须由用户明确指定 plan 和章节后修改。
  - **移除** — 移除独立的 `exp` 实验模块与基准计划（base plan）模块及相关 skill：实验目标统一用 `exp-plan` 管理，方向约束直接并入 plan 目标约定。
  - **变更** — **破坏性升级**：v2.0 采用全新工作区结构，不支持从 1.x 工作区直接升级（更新前会直接拦截，不写入文件），需新建工作区使用。

- **v1.10.0**（2026-12-22）
  - **新增** — 分层 handoff 交接：将「人工梳理的续接摘要」与「近期真实对话原文」结合，支持四档长度（`compact`、`standard`、`deep`、`max`），消费交接时可选保留或归档（默认仍删除）。
  - **变更** — handoff 入口更直观：以 `/agentspace-handoff-produce` 和 `/agentspace-handoff-consume` 两个命令作为用户入口，起草、检查、定稿等多步流程由 agent 在后台自动完成。

- **v1.9.4**（2026-12-04）— 维护版本：仅 README 排版整理，无功能变化。
- **v1.9.3**（2026-12-03）— 维护版本：文档与 skill 表述优化；收尾时不再因已弃用的 parallel skill 提示做深度检查。

- **v1.9.2**（2026-12-03）
  - **变更** — 健康检查时机微调：查看 `/agentspace-status` 和切换 standalone 模式时会再次自动执行 doctor 检查，日常会话收尾仍不做深度检查。

- **v1.9.1**（2026-12-03）
  - **变更** — 深度健康检查（doctor）默认改为仅显式触发：日常收尾和工作区初始化不再自动运行，需要时由用户主动调用（status 等场景随后在 v1.9.2 微调）。

- **v1.9.0**（2026-12-02）
  - **新增** — 新建工作区时，根目录 `AGENTS.md` 默认加入中文沟通规范（含禁词表）。

- **v1.8.3**（2026-12-02）
  - **新增** — doctor 报告开头增加工作区快照概览，未提交文件按负责人分组展示。
  - **变更** — 关联的 iteration 尚未完成时，plan 不允许直接关闭。

- **v1.8.2**（2026-12-02）
  - **变更** — skill 触发方式分类更明确：区分「仅用户显式调用」（active）与「按场景自动触发」（passive）两类；已弃用的 `agentspace-parallel` 标记为默认禁用、仅限显式指定。

- **v1.8.1**（2026-12-02）
  - **新增** — 笔记（notes）生命周期管理：支持标记笔记状态、被谁替代以及当前有效版本，过期结论更容易识别；doctor 一致性问题提示更丰富。

- **v1.8.0**（2026-12-01）
  - **新增** — 「发现错误当场修正」规则：agent 发现台账记录与代码、commit、环境配置等真实事实矛盾时，立即修正并注明依据，不留过期信息；涉及目标方向的修改仍需用户确认。

- **v1.7.4**（2026-12-01）
  - **变更** — 工作区结构与生成内容改为英文优先（标题、表格、状态词、模板、skill 等统一），既有工作区可自动迁移到新格式。

- **v1.7.3**（2026-11-25）
  - **移除** — 取消内置的 `examples` 与 `tests` 模块：可复用配置和测试脚本回归代码仓库，不再放进 agent 台账。
  - **变更** — 模块布局更精简：`data` 与 `utils` 改为按需开启；`env.md` 成为记录环境配置的唯一入口；已有内容的旧模块会保留而非强行删除。

- **v1.7.2**（2026-11-25）
  - **变更** — 精简工作区规则文档与 skill 提示词，降低每轮对话的上下文占用；轻量工作区扩展到完整工作区更完整稳定。

- **v1.7.1**（2026-11-25）
  - **变更** — `/agentspace-update` 升级更安全：改为「要么全部成功、要么自动回滚」的原子更新；降级、台账有未提交改动、版本链断裂等风险在写入前直接拦截；`.gitignore` 中的用户自定义内容升级后保留。

- **v1.7.0**（2026-11-25）
  - **变更** — `agentspace-parallel` 弃用：多 plan 并行默认改用宿主 agent 自带的原生 worktree 能力，合回时每个 plan 压缩为一个 commit；旧 skill 保留但仅在用户明确要求时使用。

- **v1.6.1**（2026-09-24）
  - **变更** — 一个实验对应一个目标：同一目标的后续实验轮次归入当前进行中的实验记录，不再重复新建；实验关闭前必须写明结论。
  - **新增** — 已关闭的实验可以重新打开继续跑新轮次，之前的结论会保留在记录中。

- **v1.6.0**（2026-09-13）
  - **新增** — 轻量工作区模式（`/agentspace-init-light`）：先只启用 plan 模块、保持最小目录结构，后续可随时通过 `/agentspace-update` 扩展为完整工作区。

- **v1.5.3**（2026-09-12）
  - **变更** — `agentspace-code-clean` 代码注释规范收紧：注释必须脱离聊天记录也能看懂，禁止流水账式过程说明以及本机路径、密钥等敏感信息（同样约束 commit 说明）。

- **v1.5.2**（2026-09-11）
  - **新增** — 并行开发支持增强：支持提前预定特定 plan 编号避免并发冲突，代码仓库提交检查能识别并行 worktree 目录。

- **v1.5.1**（2026-09-11）
  - **变更** — 使用体验与门禁细节优化：plan 完成条件检查更严格、提交检查更可靠，消费 handoff 快照时先展示内容再清理。

- **v1.5.0**（2026-09-10）
  - **新增** — 基准计划（base plan）：为项目设定激活后不可随意篡改的长期方向锚点，配套用户审核流程与 `agentspace-base-plan` skill，防止 agent 跑偏目标（后在 v2.0.0 移除）。

- **v1.4.0**（2026-09-09）
  - **变更** — `agentspace-code-clean` 拆分为两种工作方式：日常自动生效的轻量代码卫生规则 + 仅在用户明确要求时才执行的大扫除式清理。

- **v1.3.1**（2026-09-09）
  - **新增** — `/agentspace-exp` 命令与 skill，支持显式登记重要实验（后在 v2.0.0 并入 `exp-plan`）。

- **v1.3.0**（2026-09-08）
  - **新增** — 独立实验记录模块（`exp`）：按需登记重要实验，按 `todo`/`doing`/`done` 生命周期跟踪。
  - **新增** — 两个实验辅助 skill：`agentspace-better-exp`（帮你把实验假设与判定标准问清楚）和 `agentspace-better-exp-report`（规范实验报告撰写）。

- **v1.2.5**（2026-09-08）/ **v1.2.4**（2026-09-08）— 维护版本：适配宿主对 skill 元数据的加载限制。
- **v1.2.3**（2026-09-08）/ **v1.2.2**（2026-09-08）/ **v1.2.1**（2026-09-07）— 维护版本：后台并发锁与参数校验加固。

- **v1.2.0**（2026-09-07）
  - **新增** — 本地并行泳道协作机制：支持多个 plan 并行推进时的状态共享、留言与排队合并（后在 v1.7.0 弃用，转向原生 worktree）。

- **v1.1.0**（2026-09-07）
  - **新增** — 工作区 `AGENTS.md` 新增归用户管理的 `User Rules`（个人长期规则）专区，agent 不会擅自修改；提交门与审计能力增强。

- **v1.0.1**（2026-09-05）— 维护版本：并行任务冲突改为只在最终合并时处理。
- **v1.0.0**（2026-09-05）
  - **新增** — `agentspace-parallel` skill：支持按 plan 开辟相互隔离的并行工作区（后在 v1.7.0 弃用）。

- **v0.6.4**（2026-09-01）
  - **变更** — `agentspace-commit` skill 更名为 `agentspace-code-clean`，管理范围从 commit 文本扩展到整体代码与注释规范；代码仓库提交检查更严格。

- **v0.6.3**（2026-08-19）
  - **新增** — 支持 Kimi（`kimi.plugin.json`），实现 ZCode、Codex、Kimi 三平台覆盖。

- **v0.6.2**（2026-08-16）
  - **新增** — 支持 Codex 插件，插件不再局限于 ZCode 平台。

- **v0.6.1**（2026-08-15）
  - **新增** — Commit 文本质量规范与 doctor 自动提交审计。

- **v0.6.0**（2026-08-15）
  - **新增** — 关键代码仓库登记与自动提交门：关联到工作区的代码仓库受到保护，避免把台账编号、实验日志或大文件误提交进代码库。

- **v0.5.3**（2026-08-11）— 维护版本：状态页近期动态展示优化。
- **v0.5.2**（2026-08-07）
  - **新增** — `/agentspace-mode` 命令与 `agentspace-mode` skill：可在 hybrid（默认，允许引用外部数据/脚本）和 standalone（自包含、外部依赖白名单管控）两种模式间切换。

- **v0.5.1**（2026-08-06）— 维护版本：plan、handoff 与更新流程稳定性加固。
- **v0.5.0**（2026-08-06）
  - **新增** — `/agentspace-status` 命令与 `agentspace-status` skill：一站式查看当前工作区进度、版本与近期动态。

- **v0.4.1**（2026-08-05）— 维护版本：handoff 一致性检查与升级修复。
- **v0.4.0**（2026-08-05）
  - **新增** — `handoff` 交接模块：通过一次性上下文快照在不同会话之间传递工作状态。
  - **变更** — **破坏性调整**：所有斜杠命令统一为 `/agentspace-*` 前缀。

- **v0.3.3**（2026-08-05）/ **v0.3.2**（2026-08-05）/ **v0.3.1**（2026-08-05）— 维护版本：更新流程更稳、逐条记录迁移结果，经验沉淀改为强制要求。
- **v0.3.0**（2026-08-04）
  - **新增** — `/agentspace-doctor` 深度健康检查：全面体检工作区一致性、链接与历史记录，支持按需分级修复（`--fix`）。

- **v0.2.12**（2026-08-04）— 维护版本：笔记与 iteration 互相引用关联加强。
- **v0.2.11**（2026-08-04）/ **v0.2.10**（2026-08-02）/ **v0.2.9**（2026-08-02）— 维护版本：更新流程加固与日常 skill 精简。
- **v0.2.8**（2026-08-02）
  - **新增** — Iteration 自动记录关联代码仓库的起始与结束 commit，代码改了什么、对应哪段记录一目了然。
- **v0.2.7**（2026-08-02）
  - **新增** — 经验知识提炼到可复用笔记（notes）的流程与标签支持。
- **v0.2.6**（2026-08-02）/ **v0.2.4**（2026-08-02）— 维护版本：模板检查与模板重复问题修复。
- **v0.2.5**（2026-08-02）
  - **新增** — 明确的会话收尾协议、结果质量门槛，以及 `[MUST]`/`[SHOULD]`/`[MAY]` 规则优先级体系。
- **v0.2.3**（2026-08-02）
  - **变更** — Iteration 重新定义为一次代码/状态变更步骤（不再等同于一轮实验）。
- **v0.2.2**（2026-08-02）— 维护版本：脚本语言统一为英文，修复中文标题截断问题。
- **v0.2.1**（2026-08-02）
  - **新增** — 新增 `data` 与 `examples` 工作区模块（后在 v1.7.3 调整）。
- **v0.2.0**（2026-07-31）
  - **变更** — skill 改为英文为主，`/agentspace-update` 支持按版本逐步自动迁移老工作区。

- **v0.1.0**（2026-07-31）
  - **新增** — 首个版本：在独立 git 管理的 `AGENTSPACE/` 目录中以 plan + iteration 双主线记录项目进展，由 agent 自动维护。

各版本详细变更与迁移指引见 `skills/agentspace-update/versions/`。

## License

MIT
