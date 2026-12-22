---
name: agentspace-init
description: "仅显式: 仅在用户显式指名该 skill 或其关键词（如“/agentspace-init”）时调用; 永不自动触发。 初始化完整的 AGENTSPACE 工作区(plan、iteration、exp、notes)。"
---

# AGENTSPACE 初始化流程

只在用户显式执行 `/agentspace-init` 时进行。任何其他情况(包括"这个项目看起来需要管理")都不得初始化。

## 步骤

1. **守卫**: `./AGENTSPACE/` 已存在 → 不重复初始化。运行 `AGENTSPACE/scripts/status.sh` 向用户汇报现状后结束。

2. **运行初始化脚本**(相对本 SKILL.md 所在目录):
   ```bash
   bash skills/agentspace-init/scripts/init-agentspace.sh
   ```
   脚本会: 创建 `AGENTSPACE/` 并拷入全部模板与脚本 → 在 AGENTSPACE/ 内 `git init` 并创建首个 commit → 项目根无 AGENTS.md 时从模板创建(已存在则不覆盖并提示)。

3. **根 AGENTS.md 已存在时**: 不覆盖。询问用户是否追加以下引导区块(带标记, 便于将来识别); 用户同意才追加:
   ```markdown
   <!-- AGENTSPACE -->
   ## AGENTSPACE

   This project's plans and iteration state are managed by `AGENTSPACE/` (its own git repo): plan packages (`dev-plan`, `exp-plan` and `research-plan`), iterations, environment, notes and handoff.

   ### When to read AGENTSPACE/AGENTS.md

   When the conversation touches this project's **plans, experiments, code changes, project iteration or state queries/changes** → read `AGENTSPACE/AGENTS.md` first and work by its rules.

   ### When not to

   Chat unrelated to this project, casual conversation, pure queries with no state change, and the user has not explicitly asked for AGENTSPACE.

   ### Hard rules

   - AGENTSPACE is initialized only through the explicit `/agentspace-init` command — never automatically
   - Index and entry state (plan.md, iterations.md, notes.md and the index.md files) is rewritten only by scripts under `AGENTSPACE/scripts/`
   - A plan is a package under `plan/NNNN-slug/` (fixed path, never moved) with required `plan.md`, `progress.md`, `content_index.md` and fixed `content/` categories; `plan/index.md` is the source of truth for status and Parent topology and root `plan.md` is a script-built tree view
   - `plan.md` is user-owned: after `start-plan.sh` pins its hash, never edit it automatically; only an explicit user instruction naming the plan and section may change it through `revise-plan.sh`
   - Experiment goals are `exp-plan` packages; research goals combining experiments with engineering work use `research-plan` with a budget envelope (its child plans are handled only by its loop). Never touch a host machine to repair hardware/OS faults: report and stop (`rule/research.md`); there is no standalone exp or base-plan module
   - Commit gate: before `git commit` in a registered key code repo (listed in `AGENTSPACE/.agentspace-repos`), run `AGENTSPACE/scripts/commit-check.sh <repo> "<message>"` and pass
   - Code, comment and commit-text hygiene follows agentspace-code-clean; cleanup of past code or history only on explicit request
   - Never read plugin development data (`skills/agentspace-update/versions/`, `DEVELOPMENT.md`, `marketplace.json`, …) unless the explicit `/agentspace-update` flow requires it
   <!-- /AGENTSPACE -->
   ```

4. **工作区分析(简单)**: 先熟悉整个工作区, 不深入:
   - 顶层目录一览(区分代码仓库 / 文档 / 数据 / 配置)
   - 找出全部 git 仓库: `find . -maxdepth 2 -name .git`(排除 AGENTSPACE/), 记录路径与最近提交
   - 各仓库的 README / 依赖文件(package.json、requirements.txt、pyproject.toml、go.mod、Cargo.toml 等), 大致判断每个仓库干什么
   - 向用户呈现简短清单(仓库 + 一句话说明), 供下一步确认

5. **主动询问三个信息**(可用 AskUserQuestion 一次收集; 用户暂无答复的项保留占位注释, 绝不编造):
   1. **goal**: 项目主要干什么 —— 实现/维护什么功能、优化什么、达到什么效果
   2. **代码运行环境**: 用什么跑代码 —— 容器 / conda / GPU / 关键依赖与启动命令
   3. **关键代码仓库**: 工作区常有多个代码仓库。请用户指明与项目强相关的关键仓库, 以及其中已有的相关代码文件(这些是下一步深入分析的对象) — **包括位于项目根目录之外的仓库**。上面的 find 只能看到项目树内, 树外仓库必须显式问路径

6. **深入分析关键代码仓库**(只针对上一步确认的仓库与文件): 读 README、目录结构、入口文件、核心模块与依赖, 弄清各关键仓库的职责、关键路径与入口。目标: 能准确写清项目背景与关键文件清单, 不需要逐行读代码。

7. **落盘(内容先与用户确认)**:
   - 根 AGENTS.md **新建**(来自模板): 填入 Project Background(goal)、Experiment Environment(环境一句话, 详见 env.md)、Key Code Repositories(路径 + 职责 + 关键入口文件/目录)
   - 根 AGENTS.md **已存在**(只写经确认的追加区块, 区块之外不动): goal 与关键仓库写入 `AGENTSPACE/AGENTS.md` 的 "Project Overview" 与 "Host Repositories" 节
   - 一律更新: `AGENTSPACE/env.md` 实验环境表(容器 / conda / GPU / 关键依赖)与 `AGENTSPACE/AGENTS.md` 的 Project Overview / Host Repositories 节
   - **登记关键仓库**(每次登记都必须用户显式同意 — 绝不自行登记): `bash AGENTSPACE/scripts/repos.sh --add <path>`。工作区内嵌宿主仓库时默认提议登记宿主(用户可拒绝); 树外仓库用绝对路径登记。登记状态存于 `AGENTSPACE/.agentspace-repos` — 只能 repos.sh 改写, 禁止手工编辑。汇报时注明探测到的形态: 内嵌(宿主需 .gitignore 豁免 AGENTSPACE/, 见第 8 步)或分开存放(无需豁免)

8. **宿主 .gitignore**: 询问用户是否将 `AGENTSPACE/` 加入宿主仓库 .gitignore(推荐, 避免宿主 git 跟踪嵌套仓库); 同意才修改。

9. **汇报**: 创建了哪些文件、首个 commit、工作区分析结论(仓库清单)、三问落盘位置; 下一步: 当用户需要建计划时建议使用显式入口 `/agentspace-plan`(唯一计划创建入口)——初始化绝不自动创建任何计划。

## 边界

- 只初始化; 不替用户做任何 plan/iteration 操作
- 除"追加 AGENTSPACE 引导区块"(经确认)外, 不修改项目根已有文件; 新建的根 AGENTS.md 直接按三问结果填写
- 三问中用户未答复的项留占位注释, 不编造
- git 操作仅限 AGENTSPACE/ 内部
