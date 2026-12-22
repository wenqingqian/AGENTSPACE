---
name: agentspace-handoff
description: "仅显式: 仅在用户显式指名该 skill 或其关键词（如“/agentspace-handoff-produce”）时调用; 永不自动触发。分层 12-30k 上下文检查点(默认 24k), standalone 或 AGENTSPACE。"
---

# AGENTSPACE Handoff(分层会话交接)

handoff 是给下一个会话用的**分层上下文检查点**: 结构化摘要(会话演进、决策、死路、状态、验证) + 机械提取的**近期 transcript 窗口**。它是外部 compact——不会缩小当前会话的 context; 需要新会话(或清空)后再 consume。

核心与 AGENTSPACE 解耦: 存在 `./AGENTSPACE` 时默认写入该工作区, 否则写入 `./.handoff`。AGENTSPACE 只是周转空间; handoff 文件本身是可移植的 Markdown。

## 0. 用户接口契约

- 用户入口是 `/agentspace-handoff-produce` 与 `/agentspace-handoff-consume`(无命令的平台直接指名调用 `agentspace-handoff` skill)。
- 下面的 wrapper、extractor、生命周期脚本、索引全部是**内部实现**。绝不要让用户去运行脚本或复制命令。
- produce 之后, 用户直接开新会话并用 `/agentspace-handoff-consume`(或直接调用 skill)消费; 不要用平台的 compact。

## 1. 触发守卫

仅当用户显式执行 `/agentspace-handoff-produce` 或 `/agentspace-handoff-consume`, 或显式要求运行 `agentspace-handoff` skill 的 produce/consume 流程时进行。绝不自动触发(收尾时不、会话开始时也不)。会话恢复时如果发现有 handoff 等待, **提议**用户 consume, 未经确认不自动消费。

## 2. Produce 流程

1. **确定 root(内部)。** 在项目根运行。本 skill 旁的 `scripts/handoff.sh` 在存在 `./AGENTSPACE` 时默认用它, 否则用 `./.handoff`。不要为了 handoff 新建工作区。
2. **先更新常驻状态(AGENTSPACE 模式)。** 刷新当前计划的 `progress.md` Current state 与进行中迭代 readme 的 Goal / Code changes, 再运行 `AGENTSPACE/scripts/status.sh` 取快照。standalone 模式改为记录 `git status`、`git log -1` 与相关环境事实。
3. **语义命名**——名字是下个会话“看名字就能想起来”的依据。绝不用 `xxx-2`/`xxx-3`, 冲突直接拒绝。从会话主题提炼; 只有在最后关头才用 `session-<时间戳>` 兜底。
4. **生成草稿(内部执行; 用户不会输入这些命令):**
   ```bash
   bash <本 skill 目录>/scripts/handoff.sh --produce --draft \
     --name <名> --description "<一句话>" --profile deep
   ```
   extractor 会尝试解析当前目录最近的本地会话 transcript, 自动填 `## Session evolution`(时间线脚手架)与 `## Recent window`; 没有本地会话时保留给你手写这两节。要固定会话加 `--session <id>`; 导出的 transcript 用 `--transcript <jsonl|json|md>`。
   - profile: `compact` 12k、`standard` 20k、`deep` 24k(默认)、`max` 30k; `--budget N` 覆盖。除非用户指定, 用 `deep`。
   - 草稿在 `handoff/.drafts/`, 不进入 `--list`, 不写索引。
5. **填写 curated 各节。** 先读生成的时间线与近期窗口; 除非纠正错误事实, 不要改写近期窗口。
   - `How to resume` — 阅读顺序、第一个动作、不要重复的事。
   - `Project context`、`Objective & constraints`、`Current state` — 项目/环境、用户目标与验收标准、branch/HEAD/状态、正在运行或阻塞的事。
   - `Session evolution` — 把机械时间线写成因果主线: 意图 → 动作 → 观察 → 决策/状态变化; 保留用户修正和顺序。
   - `Decisions & rationale` — 决策、理由、被否决的替代方案。
   - `Dead ends / do not retry` — 失败尝试与不要重试的路; 没有就写 `None`。
   - `This session` — 做了什么、关键改动、`data/` 产物、精确命令。
   - `Next steps` — 有序任务清单; 首个非注释行会被 doctor [11] 解析。
   - `Open questions`、`Files & verification`、`References` — 待用户拍板的事项、文件/符号/测试/未验证项、`plan:NNNN` / `iteration_NNNN` / notes / 路径。
   - 保留精确路径、符号、命令、错误原文、SHA 与标识符。`deep` 下目标约 10k curated + 14k 近期窗口。
6. **入索引前检查(内部):**
   ```bash
   bash <本 skill 目录>/scripts/handoff.sh --check --draft --name <名> --strict
   ```
   空节、缺 `Next steps`、近期窗口过短、deep 总量不足都会失败; transcript 本身很短时允许短 handoff。
7. **Finalize(内部; 再检查、移动草稿、写索引行):**
   ```bash
   bash <本 skill 目录>/scripts/handoff.sh --finalize --name <名> --description "<一句话>"
   ```
   AGENTSPACE 模式下里程碑提交索引: `git -C AGENTSPACE add -- handoff/index.md && git -C AGENTSPACE commit -m "handoff: <名>"`。standalone 模式的存储位于 `.handoff/`; 若不打算跟踪其索引, 把 `.handoff/` 加进项目 `.gitignore`。
8. **只报告结果。** 告诉用户 handoff 已就绪, 下个会话用 `/agentspace-handoff-consume --name <名>`(或直接调用 skill)开始; 不要粘贴文件、不要贴脚本输出、不要让用户再运行任何东西。

## 3. Consume 流程

用户执行 `/agentspace-handoff-consume`(或直接调用 skill); list/read/consume 都由 skill 内部完成。

1. 用户未给 `--name`: 运行 `--list`, 展示 `name | description | location | time`, 问用户消费哪个。
2. **完整读取文件**, 顺序: `How to resume` → `Objective & constraints` → `Current state` → `Session evolution` → `Next steps`; 再读 `Decisions`、`Dead ends`、`Files & verification`、`References`。`Recent window` 当证据用——需要精确原文时检索它, 不必逐字背。
3. **先与工作区对账**: AGENTSPACE 模式跑 `status.sh`; standalone 跑 `git status`/`git log`。handoff 与工作区冲突时以工作区为准, handoff 视为过时。
4. 读取完成后(绝不在读取前——读取中途崩溃不能丢文件)内部删除:
   ```bash
   bash <本 skill 目录>/scripts/handoff.sh --consume --name <名>
   ```
   默认删除文件与索引行; `--keep` 两者保留(调试/转交第二个会话); `--archive` 移到存储的 `archive/` 子目录(`AGENTSPACE/handoff/archive/` 或 `.handoff/archive/`)并删索引行。
5. handoff 引用的 `plan:NNNN` / `iteration_NNNN` / notes / 文件按工作区 Reading Rules 按需加载。

## 4. 边界

- **外部 compact**: produce 不会缩小当前 context; 它的用途是开新会话, 让 checkpoint 成为新会话的入口。
- 在平台 auto-compact 触发**之前** produce——compact 一旦替换 transcript, 细节已经丢了。
- 用户入口始终是 skill/命令; 脚本只是实现细节。
- 绝不自动触发; 不先读取绝不消费; 冲突绝不自动改名。
- AGENTSPACE 模式下 handoff 文件、草稿与归档被 gitignore, `handoff/index.md` 入 git 且仅脚本改写; standalone 模式下整个存储是 `.handoff/`, 除非选择跟踪索引否则本地保留。草稿在 `<store>/.drafts/`。
- handoff 是快照而非事实源——ledger、代码与测试结果始终是权威。
- 默认 24k(四档 12–30k)是有意为之: 近期窗口让下个会话不必重新检索半个工作区就能继续。
