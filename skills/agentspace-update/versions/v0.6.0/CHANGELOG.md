# AGENTSPACE v0.6.0

Upgrade from v0.5.3. Date: 2026-08-15

## Summary

- **Key code repository registry**: new management-state file `AGENTSPACE/.agentspace-repos` (one path per line, `#` comments allowed) + the only write entry point `scripts/repos.sh` (`--add`/`--remove`/`--list`, physical-path + git toplevel normalization, refusing to register AGENTSPACE itself). Registration/deregistration requires explicit user confirmation (the rule lives at the skill/AGENTS.md layer). Form semantics settled: embedded (the host exempts AGENTSPACE/ via .gitignore or .git/info/exclude) vs stored separately (off-tree repository registered by absolute path); the form is a derived fact and is not stored.
- **agentspace-commit gate (new skill + new script `scripts/commit-check.sh`)**: every commit in a registered repository must pass the gate first (exit 0 allow / 1 block / 2 not registered). The message bans standard ledger ids `plan:0\d{3,}` / `iteration_0\d{3,}` (as_norm_id %04d zero-padded form, anchored on leading zeros, whole message, case-insensitive; natural text and years are not false-positived, variants go to the agent semantic layer); hard file blocks = `AGENTSPACE/` paths + experiment-output signatures (`events.out.tfevents.*`, top-level `wandb/`/`mlruns/`/`lightning_logs/`) + single blob ≥ 50MB; WARN (not blocking, agent decides) = data/model extensions ≥100KB + top-level output directories (runs/outputs/checkpoints/logs/results/exps/experiments). Post-block redirection: unstage → mv into iteration_NNNN/data/ → suggest adding .gitignore (requires user consent). The ledger repository is always exempt; the gate has no --force valve; no git hooks installed.
- **doctor [14]/[15]**: [14] registry consistency (row validity / embedded shield git check-ignore behavior detection / ls-files+gitlink leakage / hot repositories within maxdepth 2 of the project root not registered in a 7-day window warning (enabled only when the registry is non-empty — empty registry = opted out of management, soft hint in status); repositories nested inside a registered repository are exempt only when the parent tracks them as a gitlink (a true submodule)); [15] post-hoc scan of the message + touched paths of the latest 20 commits in each registered repository (rules from the same lib.sh constants as commit-check.sh). [15] always only reports; no tier rewrites history. doctor [13] exempts external references inside registered repositories from whitelist semantics.
- **status multi-repository**: `## 项目总览` gains a `### 关键代码仓库` section (one line per repository: name/path/branch/dirty count/latest commit/↑↓); the `### 代码提交` section is registry-driven (a `####` block per repository, latest 3, stat/correlated back-reference/summary soft slot unchanged); an empty registry falls back to the old single-host behavior and annotates `(未登记 …)`.
- No structural module changes (module list unchanged; new files are all management-state/scripts).

## Changes

### [Addition] `.agentspace-repos` registry + `scripts/repos.sh`
- **What**: New management-state file `AGENTSPACE/.agentspace-repos` (seed = 5 comment header lines, no data rows; one of the lines explains: the registration row for the project root itself (the host) stores an absolute path — the root is not within the "inside the root" relative scope, so moving the project directory invalidates that row, which doctor [14] reports and re-running --add fixes) and new script `scripts/repos.sh`. Repositories inside the project root store relative paths; off-tree ones store absolute paths; on registration `cd -P` physicalizes and `git rev-parse --show-toplevel` normalizes to the repository root.
- **Why**: Key code repositories previously existed only as prose in AGENTS.md — scripts could not consume them; the commit gate / doctor / status all switched to consuming the registry.
- **Migration**:
  1. `scripts/repos.sh` is deployed automatically by **step 8a** (the whole scripts replacement includes new files; chmod +x already covered).
  2. Seed file (the 8a replacement of scripts/templates/.gitignore does not include it, must be explicit): if `AGENTSPACE/.agentspace-repos` does not exist, copy `skills/agentspace-init/assets/agentspace/.agentspace-repos` → `AGENTSPACE/.agentspace-repos`. If it already exists, leave it alone.
  3. **Registration backfill (agent analysis + user confirmation, both required)**:
     a. Host detection: if `git -C AGENTSPACE/.. rev-parse --show-toplevel` succeeds and != AGENTSPACE itself → propose registering the host to the user (default suggestion, the user may refuse): `bash AGENTSPACE/scripts/repos.sh --add <宿主根>`.
     b. Read the AGENTSPACE block in the root `AGENTS.md` (if it has repository prose) and the prose in the "根仓库简介" section of `AGENTSPACE/AGENTS.md`, extract the repository paths mentioned, verify each one is a git repository, then **confirm with the user one by one**, registering each as it is confirmed (`repos.sh --add`).
     c. The user refusing everything = an empty registry, a legal state (status falls back to single-host detection, no warnings generated).
  4. After registration run `bash AGENTSPACE/scripts/repos.sh --list` to show the final result.

### [Feature] `scripts/commit-check.sh` commit gate
- **What**: New script. Usage `commit-check.sh <repo-path> "<draft-message>"` (message is a required argument — omitting it exits 3, never silently skipping the message check); exit 0 allow / exit 1 block (prints the full violation list) / exit 2 not registered / exit 3 usage or precondition error (missing message / not in a git work tree). Rule constants defined in one place in `lib.sh` (`COMMIT_BAN_PLAN_RE` / `COMMIT_BAN_ITER_RE` / `COMMIT_BLOCK_BYTES` / `COMMIT_WARN_BYTES` / `COMMIT_SIG_DIRS` / `COMMIT_OUT_DIRS` / `COMMIT_DATA_EXTS`).
- **Why**: Two incident classes actually observed — code-repository commit messages mixed with plan:/iteration_ ledger ids; programs with hardcoded output paths caused experiment data to be committed. The script layer catches the standard forms (zero-false-positive goal); variants and natural language go to the agent semantic layer (agentspace-commit skill).
- **Migration**: handled by step 8a (whole scripts replacement includes new files).

### [Feature] doctor.sh [14][15] + [13] registered-repository exemption
- **What**: [14] key repo registry (registration-row validity/embedded shield/hot repositories not registered (enabled only when the registry is non-empty; nested repositories are exempt only when the parent repository tracks them as a gitlink) — repairs are always tier-2 user-confirmed, --fix never touches the registry or host files automatically); [15] commit discipline audit (latest 20, report only); [13] prints `[ok] 登记仓库内` for external references covered by `as_repo_covered` and skips whitelist evaluation. New lib.sh functions: `as_repo_canon` / `as_repos` / `as_repo_registered` / `as_host_root` / `as_repo_covered`.
- **Why**: The registry needs a consistency doorkeeper; the gate is up front, [15] is the post-hoc safety net (manual commits / agent failure).
- **Migration**: handled by step 8a (lib.sh / doctor.sh fully replaced). Note: after the update [15] may report red for **pre-existing historical violations** — this is the normal output of a post-hoc audit; it only reports, and disposition is up to the user.

### [Feature] status.sh key code repositories + multi-repository code commits
- **What**: A `### 关键代码仓库` section is added under `## 项目总览`; the `### 代码提交` section becomes registry-driven (title `### 代码提交 (关键代码仓库 · 每仓库最近 3 条)`, one `#### <name> (<path>)` block per repository); when the registry is empty it falls back to the old format `### 代码提交 (宿主仓库 · 最近 5 条)` with a first-line note `  (未登记 — 回退宿主仓库探测; 建议登记关键代码仓库)`. Constant `STATUS_REPO_COMMITS=3`.
- **Why**: Code activity in multi-repository projects previously only showed the single host; registered repositories (especially off-tree ones) were completely invisible.
- **Migration**: handled by step 8a (status.sh fully replaced). The /agentspace-status skill-side template and subagent prompt are already in sync (plugin-side, no workspace action needed).

### [Addition] `AGENTSPACE/AGENTS.md` key code repositories section + structure tree + discipline (8b exact text)
- **What**: Three changes to the workspace AGENTS.md.
- **AGENTS.md (step 8b — agent action, exact insertions)** (execute verbatim):
  1. **Insert new section**: insert before the `## 结构` line (full text, verbatim):

     ```markdown
     ## 关键代码仓库

     > 登记处 = `.agentspace-repos`(一行一个仓库路径: 项目根内相对路径, 树外绝对路径; 物理路径 + git toplevel 规范化)。
     > **只能由 `scripts/repos.sh` 改写**(`--add` / `--remove` / `--list`); 每次登记/出册必须用户显式确认, agent 不得自行登记。
     > AGENTSPACE 自身(台账仓库)永远豁免、永不在册。

     - **形态**: 内嵌(工作区在代码仓库内 — 宿主须经 .gitignore 或 .git/info/exclude 豁免 AGENTSPACE/, 宿主历史不出现其内容与 gitlink)或分开存放(仓库在树外, 按路径登记)。形态是派生事实, 不存储。
     - **commit 门(MUST)**: 在登记仓库执行 `git commit` 前, 必须先运行 `scripts/commit-check.sh <仓库> "<message>"` 并通过(exit 0); 未登记仓库(exit 2)先登记后提交。完整规则见 agentspace-commit skill。
     - **message**: 记账 id(plan:NNNN / iteration_NNNN)与记账叙述永不进入代码仓库 commit; 归属由 iteration readme 的宿主 SHA 记录承担。
     - **文件**: 实验产物(`events.out.tfevents.*`、顶层 wandb/mlruns/lightning_logs、≥50MB blob)阻断; 数据扩展名 ≥100KB 与顶层输出目录为 WARN(agent 结合仓库上下文判断); 阻断后导流: unstage → `mv` 进 iteration_NNNN/data/ → 建议补 .gitignore(须用户同意)。
     - **standalone 模式**: 登记仓库是工作对象, 豁免白名单语义(doctor [13] 不报违规)。
     - **审计**: doctor [14](登记一致性/内嵌盾牌/热仓库未登记)与 [15](近期 commit 事后扫描, 只报告不改历史)。
     ```

  2. **Structure tree**: inside the `## 结构` code block, after the line `├── register.md        ← 按需扩展模块注册表` insert:
     `├── .agentspace-repos  ← 关键代码仓库登记处(一行一路径; 只能由 scripts/repos.sh 改写)`
     and replace the whole line `└── scripts/           ← 状态流转脚本(索引与条目的唯一写入口)` with:
     `└── scripts/           ← 状态流转与登记脚本(索引/条目/登记处的唯一写入口) + commit 检查门(commit-check.sh)`
  3. **Discipline section**: replace the whole line `- **[MUST] scripts-only**: plan.md / iterations.md / plan/index.md / iterations/index.md **只能由 scripts/ 改写**, 禁止手工编辑` with:
     `- **[MUST] scripts-only**: plan.md / iterations.md / plan/index.md / iterations/index.md 与 .agentspace-repos **只能由 scripts/ 改写**, 禁止手工编辑`
     and insert after the `- **[MUST] 创建前确认**: …` line (full text, verbatim):

     ```markdown
     - **[MUST] commit 门**: 登记仓库 commit 前必过 `scripts/commit-check.sh <仓库> "<message>"`(见 关键代码仓库 节); 未登记仓库先登记后提交; 登记/出册必须用户显式确认
     ```
     Replace the whole line `- 只在 AGENTSPACE/ 内做 git 操作; 宿主仓库代码状态用 commit sha 记录, 需要时存 diff(对宿主 HEAD)到 data/` with:
     `- agentspace 记账的 git 操作只在 AGENTSPACE/ 内; 代码仓库的 commit 受 commit 门约束(见 关键代码仓库 节), 代码状态用 commit sha 记录, 需要时存 diff(对宿主 HEAD)到 data/`

### [Addition] root AGENTS.md commit gate iron rule line (8b)
- **What**: Adds the commit gate iron rule to the AGENTSPACE block of the root AGENTS.md.
- **Migration** (step 8b): In the root `AGENTS.md`'s `### 硬规则` section (or, if the root AGENTS.md is the marker block appended by init, within the block's `- 硬规则: …` line family), insert one line after the rule line "index/entry state can only be rewritten by scripts":
  - Template-created form (has a `### 硬规则` section), insert (full text, verbatim):

    ```markdown
    - commit 门: 在已登记关键代码仓库(AGENTSPACE/.agentspace-repos)执行 `git commit` 前, 必须先运行 `AGENTSPACE/scripts/commit-check.sh <仓库> "<message>"` 并通过; 未登记仓库先登记(用户确认)后提交
    ```
  - Marker-block form (`<!-- AGENTSPACE -->` block, with `- 硬规则: …` style lines): `- 硬规则(commit 门): 在已登记关键代码仓库(.agentspace-repos)执行 git commit 前, 必须先运行 AGENTSPACE/scripts/commit-check.sh <仓库> "<message>" 并通过; 未登记仓库先登记后提交`
  - If the user originally declined the bootstrap block and the root AGENTS.md is not in template form → this item is not-applicable, skip it (do not modify the user's file without permission).

### [Addition] plugin side: agentspace-commit skill + init/status/mode skill updates
- **What**: Adds `skills/agentspace-commit/SKILL.md` + `SKILL.zh-CN.md` (the gate's full rules: flow/message semantic layer/file rules/redirection/boundaries); `skills/agentspace-init` (step 3 bootstrap block iron rule line + step 5 explicit off-tree repository question + step 7 registration action); `skills/agentspace-status` (multi-repository template + SHA@REPO pairing prompt); `skills/agentspace-mode` (cue line for registered-repository whitelist exemption); `skills/agentspace` (discipline-section commit gate pointer, one line each in EN and zh-CN).
- **Why**: For the gate to take effect it must land at both layers — the session entry (bootstrap block/daily skill) and the trigger description; init makes the registration action a first-class citizen of the initialization flow.
- **Migration**: plugin-side only (no workspace action; the workspace-side counterpart = the 8b entries for AGENTS.md and the root AGENTS.md above).
