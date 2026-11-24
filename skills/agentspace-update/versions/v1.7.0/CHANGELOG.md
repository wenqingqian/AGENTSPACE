# AGENTSPACE v1.7.0

Upgrade from v1.6.1. Date: 2026-11-25

## Summary

- agentspace-parallel skill 进入弃用状态(保留不删除, 只修缺陷不加功能): 多 plan 并行开发默认走宿主 agent 的原生 worktree 能力
- 该 skill 仅两种情况使用 — 用户明确要求; 原生 worktree 不适用且该 skill 更合适(agent 附理由提议一次, 用户确认后才用); 泛化触发词移除
- 工作区 AGENTS.md 并行工作区约定补原生 worktree 默认规则: worktree 会话经携带 AGENTSPACE/ 的项目根路径调用台账脚本与 commit 门; 合回 = 一个 plan 每仓库恰好一个 squash commit
- plan / iteration 模板注释不再指向该 skill; 中英双语 skill 与 README 同步; 脚本零改动, 泳道机制(parallel-workspace.sh、doctor [15] 泳道审计、status 泳道折叠)保留; 新增 t41 回归

## Changes

### [Deprecation] agentspace-parallel: 默认改走宿主原生 worktree, skill 仅显式使用
- **What**: `agentspace-parallel` skill 标记为已弃用(保留不删除, 只修缺陷、不加新功能)。多 plan 并行开发的默认路径改为宿主 agent 的原生 worktree 能力; 该 skill 仅两种情况使用 — ① 用户明确要求(点名该 skill 或坚持用它); ② 原生 worktree 不适用且该 skill 更合适, 此时 agent 附理由提议一次、用户确认后才用。skill 中英双语 description 以弃用标记开头并移除泛化触发词("同时做第二个 plan" / "work on two plans at once" 类请求不再触发), 正文顶部新增"弃用闸门"节, §2 适用性检查首条为同一闸门。工作区 AGENTS.md 的 `[MUST] 并行工作区约定` 行改写: 默认走原生 worktree + 两种例外, 并补两条与 worktree 由谁创建无关的默认路径规则 — worktree 会话不携带 AGENTSPACE/(gitignore 内容不随 worktree 检出), 台账脚本与 commit 门经携带 AGENTSPACE/ 的项目根路径调用(内嵌形态下项目根即该仓库的主检出; commit 门的仓库参数传 worktree 路径, 注册仓库的 worktree 按同一仓库过门); 合回主线 = 一个 plan 每仓库恰好一个 squash commit(先吸收主线变更并复测; 不 fast-forward, 主线不留 merge commit)。泳道专属机制原样保留: `scripts/parallel-workspace.sh`、`new-plan.sh --claim`、commit 门的 worktree 识别、doctor [0] 泳道点名 / [14] 固定位置扫描 / [15] 泳道审计、status 泳道折叠; 协同表数据文件的 .gitignore 契约不变。
- **Why**: 多数 agent 宿主已原生提供 worktree, 隔离工作目录不再需要一套重协议才能获得, 而与 worktree 由谁创建无关的纪律(共用台账的写法、合回形态)必须留在默认路径上。
- **Migration**:
  1. **AGENTS.md (step 8b — agent action, exact replacement)**(逐字执行, 共 1 处编辑; 文本与规范资产 `skills/agentspace-init/assets/agentspace/AGENTS.md` 一致, 以资产为校对源): 在 纪律 节定位以 `- **[MUST] 并行工作区约定**: 多 plan 并行开发走 agentspace-parallel skill(PR-like 本地泳道)。` 开头的那一整行(单行 bullet; 行首标题 `- **[MUST] 并行工作区约定**:` 相同而后续接文字被工作区改写过的, 同样是目标行), 将**内置内容**替换为:
     ```markdown
     - **[MUST] 并行工作区约定**: 多 plan 并行开发**默认走宿主 agent 的原生 worktree 能力**; `agentspace-parallel` skill(PR-like 本地泳道)**已弃用**(保留不删除, 只修缺陷不加功能), 仅两种情况使用 — ① 用户明确要求; ② 原生 worktree 不适用且该 skill 更合适(agent 附理由提议一次, 用户确认后才用)。原生 worktree 会话不携带 AGENTSPACE/(gitignore 内容不随 worktree 检出): 台账脚本与 commit 门经**携带 AGENTSPACE/ 的项目根路径**调用(脚本取 `<项目根>/AGENTSPACE/scripts/...`, 内嵌形态下项目根即该仓库的主检出; commit 门的仓库参数传 worktree 路径 — 注册仓库的 worktree 按同一仓库过门); 合回主线 = 一个 plan 每仓库恰好一个 squash commit(先吸收主线变更并复测; 不 fast-forward, 主线不留 merge commit)。锁目录 `.locks/` 与该 skill 的固定位置 `worktrees/<plan-id>/<仓库名>/` 在**项目根**(非 AGENTSPACE/ 内); 内嵌形态下宿主仓库必须先经 .gitignore 豁免这两个路径(锁 owner 文件含记账 id 字面量, 被 `git add -A` 扫入会触发 commit 门)。并行期台账写操作: 脚本自带锁, 内容文档写前取 `.locks/ledger/`(mkdir 原子锁, 语义同 `scripts/lib.sh` 的 as_lock); 永不 `git -C AGENTSPACE add -A` 一把梭(逐路径 add)
     ```
     内置内容与工作区增补的分界: v1.6.1 的内置旧行以 `(逐路径 add)` 结尾, 该串在行内仅出现一次 — 行内第一个 `(逐路径 add)`(含)之前为内置内容, 整段替换为上述文本; 其后的文字是工作区增补, 原样接在新行末尾, 不得丢弃。该行已含 `**已弃用**` 字样则本编辑为 no-op(已迁移)。目标行找不到或多于一条时本项记 skipped 并向用户报告, 不得猜测或整行覆盖。
  2. **根 AGENTS.md**: 无操作(项目根 AGENTS.md 不含并行约定内容)。
  3. **进行中的泳道不强制迁移**: 已按该 skill 开着的 worktree 泳道按原协议收尾(skill 各节对两种例外情形与既有泳道仍然有效); 新开的并行工作一律默认走宿主原生 worktree。希望保留旧默认行为(并行即用该 skill)的工作区: 由用户在 AGENTS.md 用户规则节写入一条规则, agent 不得代写。
  4. 插件侧(skill 双语 / README)随插件发布, 工作区无需操作。

### [Fix] 模板注释不再指向 agentspace-parallel
- **What**: `templates/plan.md` 的"改动面声明"注释去掉对 agentspace-parallel skill §2 的指向, 改为按"与其他进行中 plan 的改动面是否相交"描述; `templates/iteration-readme.md` 环境节的并行锚点行格式由 `<repo> plan-<id>:<base-sha>` 改为中性的 `<repo> <worktree 分支>:<base-sha>`; "结果"/"日志"节的并行注释改用中性术语(验证档位、worktree 分支、吸收主线后的基点), 不再使用仅该 skill 定义的 T0-T3 层级与泳道/absorb 用语。两个模板的节结构不变。
- **Why**: 默认路径已不是该 skill, 每次建 plan 都会读到的模板注释不应再把 agent 引向一个已弃用的 skill。
- **Migration**: (handled by step 8a) 两个模板随步骤 8a 整体替换, agent 无需手动操作。既有 plan 文档与 iteration readme 中的旧注释不追改。

### [Addition] 发版工具与门禁同步
- **What**: verify-release [8] 新增 agentspace-parallel 弃用机制对(默认原生 worktree / 提议一次并等待确认, EN/zh 各一短语); tests 新增 t41(弃用契约回归: skill 双语 description 与闸门、资产 AGENTS.md 行、模板中性化、README 双语、skill 与脚本保留可用、changelog 行与资产一致); t13 升级链补 v1.7.0 ops(并行约定行整行替换, 旧行钉死为 v1.0.0 原文)与收敛断言; DEVELOPMENT.md 的 CHANGELOG 标签表新增 `[Deprecation]`。均为仓库根开发工具/测试/文档, 不进入部署工作区。
- **Why**: 弃用语义须有门禁锚点, 防止后续改动静默回退到默认路由。
- **Migration**: 开发工具与测试, 工作区无需操作。
