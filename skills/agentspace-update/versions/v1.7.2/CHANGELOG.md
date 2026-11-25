# AGENTSPACE v1.7.2

Upgrade from v1.7.1. Date: 2026-11-25

## Summary

- 工作区 AGENTS.md 全家改写为英文并精简(规则一条不少): 完整版 18332 → 12070 字节, 轻量版 10251 → 8382 字节, 两份项目根模板同步英文化; 节标题由中文改为英文, 既有工作区经整体同步迁移
- 同步机制首次启用并补全: 托管节标题中英成对别名(工作区在旧中文节下添加的行迁入改名后的英文节), 用户自有节里插件自己的指引与占位注释随资产更新、工作区自己写的行原样保留, 添加行里的围栏代码块整块保留, `--baseline` 可重复且每个基线单独校验(一行同步指令同时覆盖完整版与轻量版), 每个版本的档案携带自己的两份 AGENTS.md 资产; 校验双向核对同步结果(被资产删除的托管行不得残留, 资产的托管行必须齐备)
- light 工作区的扩展路径补全: 最新版的 light 工作区也能扩展(`/agentspace-update` 提议扩展), 链条里没有同步指令时由扩展同步把 AGENTS.md 带到完整形态, `expand-light` 补齐漏掉的 `iterations/index.md` 且它创建的被 gitignore 的路径不进提交清单, 更新后仍带 light 标记即校验失败
- 常驻上下文瘦身: 日常 skill 118 → 69 行(纪律只在 AGENTS.md 写一处), skill 描述合计 7714 → 5252 字符(命令型 skill 不超过 150 字符), 全部由新增的体量门禁把关
- 里程碑提交改为逐路径暂存(AGENTS.md 两版、handoff 与 mode skill), 与并行工作区一节不再互相矛盾
- 台账脚本内部去重: 八处内联的表格行改写合并为 `lib.sh` 的 `as_set_row_cells`, 产出逐字节不变
- 发版门禁与演练同步: 中英规则词与命令对齐、init 追加块与模板一致、快照对、体量预算; 演练改用旧版本自己的 init 脚本搭沙箱, 新增 light 路径与标记行核对; 新增 t45 / t46 回归

## Changes

### [Breaking] 工作区 AGENTS.md 全家改写为英文并精简
- **What**: `skills/agentspace-init/assets/agentspace/AGENTS.md`(完整版)与 `skills/agentspace-init-light/assets/agentspace/AGENTS.md`(轻量版)整篇改写为英文: 节标题改为 `Project Overview` / `Host Repositories` / `Registered Code Repositories` / `Layout` / `Modules` / `Reading Rules` / `Discipline` / `User Rules`(`agentspace mode` 与 `agentspace edition` 两个状态块不变), `Modules` 下的十个小节改为 `plan — tasks (plan.md + plan/)` 这类英文标题; 纪律条目逐条保留, 改写只去重复与冗长措辞; 目录树由逐行注释的代码块改为一段说明, commit 门拦截/警告的阈值与模式、代码卫生的禁止清单细节指向对应 skill。两份项目根模板(`root-AGENTS.md`)同步改写为英文, 其 `## AGENTSPACE` 节补齐六条硬规则。入口表、视图、索引、模板与状态词仍为中文。
- **Why**: AGENTS.md 是每个会话都要常驻的文档, 英文对模型更易准确理解, 精简后常驻开销下降约四分之一。
- **Migration**:
  1. **AGENTS.md**: 由同步指令完成(先加 `--dry-run` 预览, 再正式执行一次; 两份基线分别是上一版的完整版与轻量版资产, 一行指令对两种 edition 都成立):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.1/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.1/agents-md-light.md"
```

     同步的行为: 插件管理的节整体替换为新资产文本; 三个用户自有节(`Project Overview` / `Host Repositories` / `User Rules`)里, 与资产或基线逐行相同的行是插件自己的指引与占位注释(整块注释按首行识别, 旧版本改过措辞的占位注释同样算插件文字), 随资产换成英文, 工作区自己写的行按原顺序保留; 没写过内容的用户自有节直接取资产文本; 自定义节原样保留; 工作区在托管节里添加过的行(包括添加在旧中文节标题下的)移到对应英文节的末尾、`<!-- workspace additions kept by the update -->` 之后。节标题对照(工作区自己的文档里若按旧名引用了 AGENTS.md 的某一节, 属于用户内容, 不改写, 在更新报告里列出提醒用户):

     | 旧标题 | 新标题 |
     | --- | --- |
     | `## 项目简介` | `## Project Overview` |
     | `## 根仓库简介` | `## Host Repositories` |
     | `## 关键代码仓库` | `## Registered Code Repositories` |
     | `## 结构` | `## Layout` |
     | `## 模块: what / when / how` | `## Modules` |
     | `## 读取规则` | `## Reading Rules` |
     | `## 纪律` | `## Discipline` |
     | `## 用户规则` | `## User Rules` |

     `AGENTS.md` 本身绝不手工编辑; 6.7 校验为这条指令的每个 `--baseline <文件>` 各加一个 `--synced <文件>`(校验以"工作区自己写的行逐行不变"核对用户自有节, 不带基线时它无法区分"插件指引换了措辞"与"用户改了内容", 会拒绝为文件作保)。
  2. `.agentspace-repos`(第 5 行注释引用了被改名的节; 由你执行的文本操作, 该文件不在 8a 的替换范围内): 前置条件 — 文件里恰好有一行 `# 登记仓库的 commit 受 scripts/commit-check.sh 门约束(见 AGENTS.md "关键代码仓库"节)。`; 把这一行替换为 `# 登记仓库的 commit 受 scripts/commit-check.sh 门约束(见 AGENTS.md "Registered Code Repositories"节)。`; 文件已含新行且不含旧行即已应用(no-op); 旧行不存在(工作区自己改写过注释)时不做任何事, 在迁移台账记 skipped。只动这一行, 登记行永不触碰; 完成后把该文件列入 6.8 的提交清单。
  3. (handled by step 8a) `scripts/mode.sh`(缺失模式块时的插入锚点同时接受 `## 项目简介` 与 `## Project Overview`)与 `exp.md`(引用 AGENTS.md Modules: exp 节)随步骤 8a 替换, agent 无需手动操作。
  4. (handled by step 8c) `.agentspace-architecture.json` 的 AGENTS.md 节名随 6.5 的架构快照复制更新。
  5. **项目根 AGENTS.md**: 用户自有文件, 不迁移。既有文件仍然有效(它只指向 `AGENTSPACE/AGENTS.md`, 不引用节名); 新初始化的项目得到英文模板。

### [Fix] 同步机制: 托管节标题别名、用户自有节的插件文字、多基线、每版资产快照
- **What**: `update-lib.sh` 的标题别名表从三个用户自有节扩展到全部托管节(中文与英文拼写归一到同一个键), 架构快照里的节名同样归一; 新增 `ul_agents_own_lines`(用户自有节里工作区自己写的行: 去掉资产与各基线在该节持有的行, 以及首行相同的整块注释), 同步与校验共用, 取不到临时文件即中止; 添加行里的围栏代码块整块保留或整块丢弃(块内每一行都是发布文本才丢弃);  `update-assets.sh sync-agents-md` 的 `--baseline` 可重复, 各基线的行合并为已知文本, 每个基线单独校验(与资产至少共享一个节标题, 否则点名拒绝), 输出新增 `agents_md_user_sections_with_content`; `update-verify.sh --synced` 增加反向检查(`sync_missing_refs`): 资产的每条托管行必须出现在工作区托管文本里, 基线、资产、工作区三个清单按同一形式归一化后比较; `new-version.sh` 为每个新版本写出 `versions/vX.Y.Z/agents-md-full.md` 与 `agents-md-light.md`(本版补上 v1.7.1 的两份), verify-release [16] 要求 v1.7.1 起每个档案都有这一对、最新一版与资产逐字节一致。
- **Why**: 没有托管节别名, 工作区添加在旧中文节下的行会被当成已删除节的残留留在原位; 没有插件文字识别, 英文标题下会留着中文的插件指引, 而按行比对又会在旧版改过措辞的多行注释上只删一半, 围栏的结束行与旧资产同形时会被丢掉而留下未闭合的代码块; 只校验基线的并集时, 一个正确的基线会让无关文件蒙混过关; 只查"被删的行有没有残留"时, 只新增行的版本跳过同步也能通过校验; 没有每版快照, 轻量工作区的扩展同步在链条里没有同步指令时无基线可用。
- **Migration**: 插件侧, 工作区无需操作; 本版的同步指令见上一块的 Migration。

### [Fix] light 工作区的扩展路径
- **What**: 前置检查新增 `edition:` 键; 最新版的 light 工作区不再被报告为"已是最新"而无路可走 — 更新 skill 第 1 步说明可扩展并经用户同意后以空链条执行事务。更新 skill 6.2 新增规则: 链条里有带同步指令的变更日志时由它完成 AGENTS.md 的转换, 否则由扩展同步完成(基线为 `versions/v<current_version>/agents-md-light.md`)。`update-assets.sh expand-light` 的文件清单补上 `iterations/index.md`(此前扩展出的工作区没有迭代索引), 它创建的每个被 gitignore 的路径(`data/` 目录, 或被工作区自己的忽略规则覆盖的入口文件与 `.gitkeep`)都不列入提交清单(`git add` 遇到被忽略的路径会拒绝整条路径列表, 按 6.8 提交会失败)。`update-verify.sh` 新增一条: 更新后 AGENTS.md 仍带 light edition 块即校验失败(更新前就是 light 的, 提示模块文件已扩展而 AGENTS.md 没跟上)。链接扫描不再读取 HTML 注释里的内容(未闭合的注释按损坏文本处理, 其后的链接照常扫描; 围栏与注释互不干扰); "新增断链"判定只扣除更新新安装的文件(标签处不存在)自带的断链(首轮迭代之前的 `iterations/latest` 指针), 更新写入了新断链的既有文件照常报告。
- **Why**: 模块文件补齐而 AGENTS.md 仍停留在轻量版、或缺少迭代索引, 都是扩展后工作区名不副实的状态, 且此前没有任何检查会报出来; 被忽略目录进入提交清单则让扩展后的提交直接失败。
- **Migration**: 插件侧, 工作区无需操作; 轻量工作区经本版更新即得到完整的 AGENTS.md(同步指令的两份基线含轻量版)。

### [Fix] 里程碑提交改为逐路径暂存
- **What**: 两版工作区 AGENTS.md 的里程碑提交由 `git -C AGENTSPACE add -A && commit` 改为 `git -C AGENTSPACE add -- <changed paths> && git -C AGENTSPACE commit -m "<type>: <summary>"`, 并写明只暂存本次改动涉及的路径; 并行工作区一条里与之矛盾的"绝不 add -A"单独一句随之并入通则; handoff skill 的提交命令改为只暂存 `handoff/index.md`, mode skill 改为只暂存 `AGENTS.md` 与 `.agentspace-whitelist`。
- **Why**: 整库暂存会把台账里无关的在途文件卷进一次里程碑提交, 并行会话之间尤其如此。
- **Migration**: AGENTS.md 随本版的同步指令更新; skill 随插件发布。既有工作区无数据迁移。

### [Addition] 常驻上下文瘦身与中英一致性
- **What**: 日常 skill(`agentspace`)由 118 行精简为 69 行: 模块规则、commit 门、scripts-only、收尾、相互引用只在 AGENTS.md 写一处, skill 保留命令、约定与 AGENTS.md 没有的内容; 恢复序列补上"有 handoff 先消费 handoff"。skill 描述全部重写: 七个命令型 skill 的描述不超过 150 字符, 命令文件的描述同步, 英文描述合计 7714 → 5252 字符。一致性修正: exp 登记口径统一为"正确性验证未经用户确认不登记"(原文"绝不登记"与 AGENTS.md 及 exp skill 不一致); doctor 与 parallel 两个 skill 的中英 MUST 计数对齐; base-plan skill 的 `retire-base-plan.sh` 用法行补齐参数。
- **Why**: 每个会话都携带 skill 清单与常驻文档, 重复的规则只会在改了一处之后变成矛盾。
- **Migration**: 插件侧, 工作区无需操作。

### [Fix] 台账脚本内部去重
- **What**: `lib.sh` 新增 `as_set_row_cells <file> <id> <error message> <column>=<text>...`(按首列定位表格行并改写指定单元格, 转义竖线前后屏蔽与还原, 文本经环境变量传入); `complete-plan.sh`、`close-iteration.sh`、`start-exp.sh`、`complete-exp.sh`、`reopen-exp.sh`、`activate-base-plan.sh`(两处)、`retire-base-plan.sh` 的八处内联改写改为调用它, 资产脚本合计 5147 → 5078 行。
- **Why**: 同一段转义敏感的 awk 在八个文件里各有一份, 任何一处修 bug 都要改八次。
- **Migration**: (handled by step 8a) 随步骤 8a 整体替换, agent 无需手动操作; 重构前后同一组生命周期操作产出的台账文件逐字节一致(t46)。

### [Addition] 发版门禁、演练工具与回归
- **What**: verify-release [8] 的规则词中英计数扩展到全部 skill, 新增 bash 代码块里脚本与参数的对齐、init 两个 skill 的追加块与模板 `## AGENTSPACE` 节逐字一致; [16] 快照对; [18] 随插件发布的入口文件(含轻量版 AGENTS.md)经更新校验的同一个扫描器检查, 不得有白名单(`iterations.md` 指向 `iterations/latest`)之外的断链; [17] 体量预算(工作区 AGENTS.md 不超过 12 KB、轻量版 9 KB、根模板 3 KB, 日常 skill 不超过 75 行, 命令型描述不超过 150 字符, 描述合计不超过 6000 字符); [9] 改为只报告行数。`rehearse-update.sh` 用旧版本自己的 init 脚本搭沙箱, 带同步指令的版本在预埋了标记行的工作区上演练并逐节核对, 另跑一条 light → full 路径, 并要求同步指令点名上一版的轻量版资产。tests: 新增 t45(light 扩展)、t46(`as_set_row_cells`), t13 的本版操作改为同步、更早版本的取文改自 v1.7.1 归档资产, t14 / t17 / t27 / t29 / t39 / t40 / t41 / t42 / t43 / t44 重钉; t14 补 [18] 反向用例, t43 补同步跳过、资产断链、双向 edition 检查用例, t44 补围栏代码块、临时文件失败、第二个基线无效用例, t45 补被忽略的 `.gitkeep` 用例。
- **Why**: 中英两份规则、模板与追加块、资产与快照都是成对维护的副本, 没有门禁就会静默漂移; 不在"住过人"的工作区上演练, 同步就只证明了空工作区能迁移。
- **Migration**: 开发工具与测试, 工作区无需操作。
