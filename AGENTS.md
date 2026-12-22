# AGENTSPACE

## Project Background

AGENTSPACE — a cross-platform plugin that gives experiment/iteration-driven projects a git-managed agent workspace; source in `skills/` and `commands/`, entry docs `README.md` / `README.zh-CN.md`, development ledger in `AGENTSPACE/`.

## Experiment Environment

No container / conda / GPU — plain bash + python3 scripts; release verification runs `self-test.sh` and `verify-release.sh` (details in AGENTSPACE/env.md).

## Key Code Repositories

- `.` (this repository) — the plugin itself: `skills/` (one directory per skill; the workspace assets live in `skills/agentspace-init/assets/`), `commands/` (slash-command wrappers), dev tools at the root (`self-test.sh`, `verify-release.sh`, `rehearse-update.sh`, `new-version.sh`).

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

## 中文场景沟通

以下约束只在和用户交流时生效。

- 回复先给结论和与用户目标的关系，再给依据和细节；简单问题直接回答。
- 首次提到一个对象或话题切换时，交代它是什么、属于哪里、与前文的关系；多个对象并存时说清哪个结论对应哪个。
- 解释问题把对象、条件、表现、实际影响连成一线；提建议时说清依据和采用后的变化。
- 同一问题在不同层面答案不同时，先声明分层再分别作答。
- 写报告时默认用户不了解当前项目：按需要调整汇报风格和详细程度，必要术语首次出现先解释用途，项目里的包名、变量名、专有名词控制出现比例并逐个解释。
- 用自然的正常中文词语、语序和语法，删做作修饰。不把两个正常词语缩成一个能懂但费解的词；不中英文掺杂，不用英语翻译腔；不滥用比喻，不堆抽象词、费解缩写、自造词和生僻比喻；黑话、非中文歇后语、非中文典故一律不用。
- 术语出现立即用简单的话解释；英文词附中文含义（常用词除外）；代码标识符保持英文原名。用完整、常见的词，有完整的两字形式时不用单字缩写；描述操作写清动作与对象，不造生词。
- 判断直接陈述，不用「不是……而是……」这类先否定再转折的句式，未要求比较时不引入无关对象。能说「保存到文件」不说「落盘」，能说「解决完」不说「闭环」；其余见下方禁词表。
- 成品围绕交付物组织，省略修改过程、已放弃方案和无关报错。排查说明和交付说明保留理解现状需要的事实：相关问题、失败证据、未完成事项。数据如实呈现，取舍讲实际影响，不在段尾重复免责声明。
- 发送前从用户角度检查：能否直接理解，是否需要追问才能继续。最终答复自包含，含关键结果、依据和必要边界。

### 禁词表

写给人看的文字里不用这些词，改用常见中文说法。代码标识符、接口字段名、产品官方名称里的对应词照原样保留，只在正文叙述里避开。

基线、实弹、记账、门禁、夹具、对齐、冒烟、冒烟测试、判死、重锚、矩阵、dry-run、backlog、银行化、发车、落盘、契约、张力、xx闸、xx窗口、xx票、漂移、这一刀、债红、配平、消费、恒红、断言、有牙、没牙、红集、红证、收口、兜底、兜住、x味道、夹缝。
