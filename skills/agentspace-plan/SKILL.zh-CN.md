---
name: agentspace-plan
description: "仅显式: 仅在用户显式指名该 skill 或其关键词（如“/agentspace-plan”）时调用; 永不自动触发。 唯一的计划创建入口: 创建 dev-plan、exp-plan 与 research-plan 计划包。"
---

# AGENTSPACE 计划创建(agentspace-plan)

> AGENTSPACE 工作区中创建顶层计划包的唯一入口。普通任务绝不创建计划; 只有用户显式调用 `/agentspace-plan` 或明确点名 `agentspace-plan` skill 时才进入。

## 0. 触发守卫与唯一入口规则

- 仅在用户显式调用 `/agentspace-plan` 或明确点名 `agentspace-plan` 时继续。绝不从普通编码、科研、状态或 doctor 工作自动触发。
- 要求工作区已存在(`AGENTSPACE/.agentspace-version.json`)。不存在时提示用户先显式运行 `/agentspace-init` 并停止; 绝不初始化工作区, 也绝不在 init 之后自动创建计划。
- **[MUST] 唯一创建入口**: 只在当前 skill 流程内创建顶层 `dev-plan`、`exp-plan` 与 `research-plan` 包。绝不从 `agentspace` 日常流程或 `agentspace-better-exp` 中直接创建(better-exp 只做实验设计并把确认后的设计交到这里)。其他 skill 与规则把建计划请求转给 `/agentspace-plan`, 不直接运行 `new-plan.sh`。
- 已运行 `research-plan` 预算包络内的子 `dev-plan` / `exp-plan` 由该父包络预授权, 只能由父循环自己创建(`research-new-child`, 见 `AGENTSPACE/rule/research.md`)。绝不手工往运行中的包络塞子计划, 也绝不脱离唯一入口/父包络规则创建其他计划的子计划。

## 1. 读取工作区规则并选定类型

先读 `AGENTSPACE/AGENTS.md` 与 `AGENTSPACE/rule/plan-packages.md`; 涉及 `research-plan`(或指定预算包络的 `exp-plan`)时同时读 `AGENTSPACE/rule/research.md`。环境、仓库与历史计划的客观事实先从文件查询, 不问用户能从环境里读到的答案。

根据用户目标与 `$ARGUMENTS`(`--kind dev|exp|research` 或自然表述)选定一个类型:

- `dev`(`dev-plan`)— 有界工程交付(功能、修复、重构、发布、结构调整); 用 `Tasks` 与 `AC-N` 检查验收。
- `exp`(`exp-plan`)— 一个可证伪的实验问题, 带假设、固定指标与对照公平性、判据、预算/停止条件及关闭用 `report.md`。若实验设计尚未达成一致, 在当前流程内借用 `agentspace-better-exp` 一次一问并带推荐答案的访谈纪律先达成共识, 再由当前 skill 创建包。
- `research`(`research-plan`)— 在签署的预算包络下把假设实验与工程修复交织推进的单一科研总目标(`AGENTSPACE/rule/research.md`); 与用户确认 `Goal`、测试 `Scope`、`Autonomy envelope` 预算上限和硬中断条件。

## 2. 确认目标与类型

- **[MUST] 创建前先确认**: 创建前与用户确认具体目标、类型以及(`exp`/`research` 的)目标阈值和预算, 除非用户本次显式调用已经无歧义写明。请求同时适合两类时推荐其中一种并说明理由。

## 3. 创建、填模板、启动

传给 `new-plan.sh` 的标题用 ASCII 英文(小写单词与数字、空格或单个连字符分隔 — 不带点号、CJK 或尾部连字符)。参考调用形式:

```bash
AGENTSPACE/scripts/new-plan.sh "English plan title" --kind dev
AGENTSPACE/scripts/new-plan.sh "English experiment title" --kind exp
AGENTSPACE/scripts/new-plan.sh "English research title" --kind research
AGENTSPACE/scripts/add-plan-doc.sh <id> <design|research|report>
AGENTSPACE/scripts/start-plan.sh <id>
python3 AGENTSPACE/scripts/as.py envelope-init <id> --max-trials 20 --max-wall-s 3600 --eval-surface evaluate.py
```

- 包直接建在永久的 `plan/NNNN-slug/`; `plan/index.md` 保存脚本写入的 `Status` 与 `Parent`, 根目录 `plan.md` 是脚本生成的树形视图。绝不手工编辑 `plan/index.md` 或根目录 `plan.md`。
- 启动前按模板填好 `plan.md`、`progress.md` 和 `content_index.md`(`start-plan.sh` 校验 `--phase ready` 并固定 `plan.md` 的 SHA-256):
  - `plan.md`: 具体 `Goal`、`Context`、`Scope`(`### In scope` 与 `### Out of scope` 都非空)、`Constraints`、类型专属节与 `Acceptance criteria` 行(`AC-1`…)。不留 `{{...}}`、`TODO` 或仅有空注释的空节。
  - `progress.md`: 保留模板精确 H2; `dev-plan` 的 `Tasks` 用 `- [ ] T01 [AC-1] ...` 覆盖每个 `AC-N`; `exp-plan` 的 `Rounds` 保持脚本生成视图(启动前允许空表); `Current state` 非空。
  - `content_index.md`: 登记 `content/` 下所有非 `.gitkeep` 文件; `content/` 只有 `.gitkeep` 时 `Entries` 表留空。
- **[MUST] 只固定一次, 启动后绝不手改**: 契约文件校验通过且经用户确认后运行一次 `start-plan.sh`。固定后 `plan.md` 归用户所有: 绝不直接编辑; 改章节须用户明确点名计划与章节后走 `revise-plan.sh`。

## 4. 可选预算包络启用

- 对 `research-plan`(或用户明确要求放进预算包络自治的 `exp-plan`), 只在用户确认数值上限(`--max-trials`、`--max-wall-s`、`--max-child-plans`、`--per-trial-timeout-s`)、`allowed_edit_paths`(`--allowed-path`)、锁定评测面 `eval_surface`(`--eval-surface`)和评测命令(`--eval-command`)后运行 `envelope-init`。
- `envelope-init` 输出 `owner_token` 并写入带哈希封存的 `content/config/envelope.json`, 状态为 `running`。只有用户明确批准现在就启动自治循环时才跑自治轮次; 向用户汇报计划 id、类型、包路径与包络摘要。
