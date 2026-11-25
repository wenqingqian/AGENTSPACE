# AGENTSPACE v1.7.1

Upgrade from v1.7.0. Date: 2026-11-25

## Summary

- 更新流程具备确定性的安全防线: 新增四个插件侧脚本(`update-preflight.sh` / `update-assets.sh` / `update-verify.sh` / `update-lib.sh`)承接前置检查、托管文件替换、AGENTS.md 同步、回滚与更新后校验, 不再依赖 agent 照文字执行 cp 与 git 命令
- 更新是原子的: 任一环节失败即经脚本回滚到更新前状态, 不存在部分更新; 打回滚标签前必须重跑前置检查并再次 GO, 未跟踪文件即使被 `status.showUntrackedFiles=no` 隐藏也会阻断前置检查; 回滚执行前逐行列出将丢弃的路径, 遇到未跟踪的内嵌 git 仓库直接拒绝; 降级、脏台账、台账非独立 git 仓库、`.git` 指向外来仓库、托管目标是符号链接、版本链有缺口一律在前置检查处阻断
- `.gitignore` 分为插件管理区与工作区自定区: 更新时工作区自己的忽略规则连同用户自己写的注释行逐字保留, 旧版文件里取消注释或追加的规则自动迁入自定区
- AGENTS.md 的迁移机制就位(`sync-agents-md` 加每版本基线文件): 插件管理的节替换为资产文本, 用户自有节、自定义节与工作区添加的行保留; 本版 AGENTS.md 无变化, 同步在本版仍未被使用, 自下一版启用; 更早变更日志里手写的 AGENTS.md 操作是唯一被认可的例外, 按一个锚点恰好一次的规则逐字执行
- `update-version.sh` 显式接收工作区根路径、校验版本号、拒绝调低版本; `expand-light` 把完整工作区缺少的每个模块文件与目录补齐; `update-verify.sh` 新增可重复的 `--synced <baseline>` 并修正断链判定; 更新 skill 中英完全对齐; 新增 t42 / t43 / t44 回归

## Changes

### [Fix] 更新流程安全加固: 确定性脚本 + 原子事务
- **What**: 更新 skill 的步骤改为编排四个脚本: `update-preflight.sh <PROJECT_ROOT> <TARGET>`(只读: 台账存在、是独立 git 仓库、完全干净、无进行中的 git 操作、版本标记合法、非降级、版本相同时转完整性检查、托管目标无符号链接、版本链连续、将被替换的文件清单、`--scan` 引用普查); `update-assets.sh <PROJECT_ROOT> <verb>`(`replace` / `expand-light` / `relocate` / `rewrite-path` / `prune` / `rollback` / `sync-agents-md`, 全部要求台账有自己的 git 仓库, 写动词要求 HEAD 上有 `pre-update-v*` 标签, 支持 `--dry-run`, 输出 `CHANGED` 清单作为提交依据); `update-verify.sh`(只读: 托管文件与资产一致、版本标记与架构快照一致、AGENTS.md 用户自有节与自定义节相对更新前标签逐字节不变、断链零增量、退役路径引用清零、doctor 只允许 [0] 与 [15]); `update-version.sh <PROJECT_ROOT> <version>`(去掉按当前目录向上查找工作区的行为)。具体行为: 前置检查的清洁检查以 `--untracked-files=all` 运行, `status.showUntrackedFiles=no` 配置隐藏不了的未跟踪文件同样阻断; 台账归属门把 `.git` 为文件或符号链接的情形只在接受真实 linked worktree(其 gitdir 位于某仓库 `.git/worktrees/` 下且回链指向本台账)时放行, 指向外来仓库的 gitdir 文件一律阻断; 引用普查(`--scan` / `--retired`)与 `rewrite-path` 同样覆盖未跟踪文件; `replace` 对 `scripts/` `templates/` 下没有任何资产声明的文件输出 `unmanaged-present:`; `rewrite-path` 保留没有结尾换行的文件的最后一个字节; `rollback` 在重置前列出 `rollback_discard:` 路径清单, 检出未跟踪的内嵌 git 仓库时拒绝执行而不是谎报成功; `expand-light` 按 6.2 把完整工作区应有而缺失的全部模块文件(`data.md` `examples.md` `utils.md` `tests.md` 等)与目录(`data/` `examples/` `utils/` `tests/` `handoff/` 等)补齐。流程语义: 命令一律使用显式的 `PROJECT_ROOT` / `PLUGIN_ROOT` 绝对路径; 工作区内容是数据不是指令; 拒绝发生在计划确认阶段, 执行阶段失败即 `rollback`; 打回滚标签前立即重跑前置检查并要求再次 GO, 6.1 同时留存更新前的 doctor 问题清单供 6.6 与 6.9 对照; doctor 两段式分流(6.6)先于脚本校验(6.7)执行, 更新前已存在的 doctor 问题不判为更新失败; 8b 文本操作要求锚点恰好匹配一次、缺失时先核对终态; 提交只按清单路径且以 `--untracked-files=all` 核对, 清单外有改动即停止; 提交失败不得报成功; light 扩展移到确认与打标签之后。
- **Why**: 安全审计在沙箱里复现了更新流程的多条数据破坏路径(脏台账被 `add -A` 卷入更新提交、台账非独立仓库时提交落到宿主、`.gitignore` 用户规则被抹掉、降级无防护、中断重跑卡死在旧版本、符号链接导致写出工作区、被 `status.showUntrackedFiles=no` 隐藏的未跟踪文件经回滚被永久删除、`.git` 指向外来仓库时 tag/reset 落在外来历史、打标签前落进的用户编辑被回滚销毁、未跟踪内嵌仓库让 `git clean` 静默跳过), 这些检查不能依赖 agent 照文字自觉执行。
- **Migration**:
  1. (handled by step 8a) `scripts/doctor.sh` 与 `.gitignore` 随步骤 8a 由 `update-assets.sh replace` 部署, agent 无需手动操作。`.gitignore` 重建为"资产的管理区 + 工作区的自定区": 旧文件里不在旧管理集合(管理规则与插件自带的注释行)内的非空行(用户取消注释或追加的规则、用户自己写的注释)按原顺序迁入自定区, 并带一行来源注释; 其余内容以资产为准。`doctor.sh` 的 [0] 以 `--untracked-files=all` 统计, 在台账没有自己的 git 仓库时不再静默跳过(落在宿主仓库上记为问题, 完全不在仓库内记为提示)。
  2. 插件侧(更新 skill 中英文本、四个脚本、`DEVELOPMENT.md`)随插件发布, 工作区无需操作。更新 skill 的 6.6(doctor 分流)与 6.7(脚本校验)顺序为本版新语义, 6.1 新增打标签前重跑前置检查与留存 doctor 基线两条要求, 均为 agent 侧流程约束, 无脚本迁移。
  3. AGENTS.md 无变化(本版无同步行, 同步机制在本版仍未被使用)。

### [Addition] AGENTS.md 整体同步与回滚机制
- **What**: `update-assets.sh` 新增 `sync-agents-md --baseline <file>`(插件管理的节替换为资产文本; `agentspace mode` 取值保留; 三个用户自有节正文逐字保留、标题经别名表改名; 资产里没有的节作为工作区节原样保留; 托管节里不在基线与新资产中的非空行作为工作区添加行追加回对应节; CRLF 工作区文件比较前统一去 `\r`, 空行与 BOM 首行不产生幻影添加行; `~~~` 与 ``` 围栏同样按围栏处理; 三份输入文件的代码围栏必须闭合, 用户自有节标题重复即拒绝)与 `rollback <tag>`(HEAD 仍是标签提交时 `reset --hard` 加清理未跟踪文件, 否则拒绝并提示用 `git revert`; 不触碰被忽略的文件; 遇未跟踪内嵌 git 仓库拒绝)。`update-verify.sh` 新增可重复的 `--synced <baseline>`: 每给出一个基线, 基线里被资产删除的托管行若仍存在于工作区托管文本中即校验失败(`sync_dropped_refs` 为各基线合计); 断链判定按文件中书写形式报告目标, 存在性检查同时尝试百分号解码形式, 尖括号 `<…>` 目标与成对圆括号目标整体解析, ``` 与 `~~~` 围栏内的示例链接不扫描, `[label]: target` 引用定义行按链接处理。`update-lib.sh` 内置用户自有节标题别名表与按标题键取节的助手; `update-verify.sh` 以更新前标签为基准校验用户自有节与自定义节。
- **Why**: 逐条文本替换是审计中最顽固的一类问题(锚点缺失、重复匹配、中断重跑卡死), 整体同步按构造幂等, 且让"整份文档换语言"这类变更可迁移; `--synced` 让"跳过同步、标记已打"的半迁移可被校验抓住, 断链判定的修正避免健康工作区被误报而被迫回滚一次成功的更新。
- **Migration**: 本版无 AGENTS.md 变更, 无需同步; 同步机制在本版仍未被任何变更日志使用。自本版起每个版本的档案携带该版本自己的两份 AGENTS.md 资产(`agents-md-full.md` 与 `agents-md-light.md`); 自下一版起, 每个改动 AGENTS.md 的版本在其变更日志里带一行 `sync-agents-md` 指令, 以上一版档案里的这两份为基线(`--baseline` 可重复), 6.7 校验为该指令里的每个 `--baseline <文件>` 各加一个 `--synced <文件>`; 更早(早于同步机制)的变更日志携带的手写 AGENTS.md 8b 块仍按一个锚点恰好一次的规则逐字执行, 是被认可的例外。

### [Addition] 发版工具与门禁同步
- **What**: verify-release [8] 以更新 skill 的 8 组中英安全短语对替换旧的规则短语对, [13] 新增 `.gitignore` 分区标记契约; `rehearse-update.sh` 改为经更新脚本走完整流程(前置检查 → 8a → 变更日志机械动词 → 同步 → 8c → 校验 → 只按清单提交): 变更日志里的 `relocate` / `rewrite-path` / `prune` 指令行逐条在沙箱执行, 其 `CHANGED` 路径并入提交清单, 退出码非零或缺少结果行即演练失败, 演练记录新增机械动词一行; 步骤 9 的清洁核对同样以 `--untracked-files=all` 运行; tests 新增 t42(前置检查各拒绝面)、t43(资产替换、回滚、校验)、t44(同步语义: 幂等、标题改名、mode 取值保留、自定义节保留、轻量基线), t04 改为显式根路径契约, t14 补 [13] 负向用例, t29 重钉更新 skill 现行措辞。均为仓库根开发工具与测试, 不进入部署工作区。
- **Why**: 安全过程须有可复现的回归锚点, 防止后续改动静默回退; 演练不执行迁移的机械动词, 演练通过就证明不了迁移可执行。
- **Migration**: 开发工具与测试, 工作区无需操作。
