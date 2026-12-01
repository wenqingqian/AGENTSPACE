# AGENTSPACE v1.7.3

Upgrade from v1.7.2. Date: 2026-11-25

## Summary

- 分类体系重划: examples 与 tests 取消内置(可复用的配置和测试脚本归代码仓库, 实验环境单开 `env.md`); data 与 utils 改为按需模块(首次使用时才创建, 空的可以移除); 登记实验的配置从 `examples/exp_spec/` 归位到 `exp/exp_spec/`
- 迁移全程可追溯: 引用普查 → 路径映射表 → 机械改写(新增 `seed` 与 `retire-module` 两个动词) + 少量 agent 判定 → 更新后"断链零增量 + 退役路径引用清零"校验; `plan/base/` 的基准计划不改写, 映射表即永久解释
- 有内容的旧模块不删: 空的 `examples`、`tests`、`data`、`utils` 移除; 有内容的原样保留并自动登记为工作区模块(`register.md`), 不丢任何文件
- AGENTS.md 的模块节改成"东西放哪"的决策表(普通运行随 iteration、exp 只收用户指定的重要实验、顶层 data/ 是输入而单元内 data/ 与 exp_data/ 是产出、配置与测试脚本归代码); iteration readme 模板新增运行记录表与 `data/runs/r<N>/` 约定
- doctor 新增只报告的组织提示([hint], 不影响退出码); 发版门禁与演练随迁移协议更新; 新增 t47 专项回归

## Changes

### [Breaking] 分类体系重划: env.md 取代 tests.md, exp_spec 归位, data 与 utils 按需
- **What**: 资产树里 `examples.md`、`tests.md`、`data.md`、`utils.md` 移除, 新增 `env.md`(实验环境的唯一事实来源)与 `templates/entry-{data,utils}.md`(按需模块的种子); 登记实验的配置目录由 `examples/exp_spec/exp_NNNN/` 改为 `exp/exp_spec/exp_NNNN/`(new-exp / complete-exp / reopen-exp / doctor [16] 同步改路径); 新增 `scripts/optional-module.sh enable|disable <data|utils>`; `register-module.sh` 增加 `--adopt <name>`; init 不再创建 data/utils/examples/tests 的目录与入口文件; 架构快照的 `modules` 只列常驻模块(plan / iterations / exp / env / notes / register / handoff), 新增 `optionalModules`(data / utils); 更新脚本新增 `seed`(从资产播种内容入口文件)与 `retire-module`(空即移除, 有内容则保留并登记)两个动词, `rewrite-path` 在没有文件命中时明确回 `nothing`。
- **Why**: 用户的三点前提 — exp 是用户专门指定、用于管理重要实验的入口, 不是什么实验都会成为 exp; `data`(运行所需的数据集等)与实验产出是两回事; examples 和 tests 常常不被使用, 即使用也缺乏组织、边界模糊。按"生命周期绑在一个工作单元还是跨单元共享"与"是怎么跑的定义还是跑了什么的记录"两条标准: 配置与测试脚本与代码同生命周期, 归代码仓库; 实验环境是项目事实, 单开一个文档; data 有明确职责(运行输入)但并非每个项目都需要, 故改为按需。
- **Migration**:
  1. (handled by step 8a) `scripts/`、`templates/` 与 `.gitignore` 整体替换: 新增 `optional-module.sh`、`templates/entry-{data,utils}.md`、运行记录节; `doctor.sh`/`status.sh` 的路径与文件清单同步。
  2. **AGENTS.md**: 由同步指令完成(先 `--dry-run` 预览, 再正式执行一次; 基线是 v1.7.2 归档里的两份资产):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" sync-agents-md --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.2/agents-md-full.md" --baseline "$PLUGIN_ROOT/skills/agentspace-update/versions/v1.7.2/agents-md-light.md"
```

     同步把模块节整节换成决策表与四个小节; 用户自有节与自定义节照旧(工作区自己写的行原样保留)。**旧模块节的残留**: 如果工作区在 `### data` / `### examples` / `### utils` / `### tests` 这些被退役的小节里添加过行, 同步会把这些小节降为"标题 + `<!-- workspace additions kept by the update -->` + 添加行"的孤立块。逐个处理: 把添加行搬到它的新家(`data.md` / `utils.md` / `notes/`), 然后删掉那个孤立块的标题与标记; 更新报告里列出每一个这样的块(`managed_drift` 行点名了其中的行)。孤立块没有任何添加行时同步已经直接丢弃, 无需处理。
  3. **env.md**: 先播种再从 `tests.md` 搬运环境事实:

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" seed env.md
```

     已存在 `env.md` 时本步是 no-op(`already env.md`)。随后由你执行一次文本搬运: 把 `AGENTSPACE/tests.md` 的 `## 实验环境` 表格里已填写的行(占位注释行除外)追加到 `AGENTSPACE/env.md` 的 `## 实验环境` 表格, 并把 `tests.md` 里对应的行删掉; `env.md` 已含同样的行时为已应用(no-op)。`tests.md` 的 `## 测试脚本` 表里的行属于代码仓库(测试脚本与代码一起版本化): 在报告里列出这些脚本路径, 由用户决定搬进哪个仓库。
  4. **exp_spec 归位**(机械, 幂等):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" relocate examples/exp_spec exp/exp_spec
```

     然后执行第 2 步的同步, **再**改写引用(顺序不能反 — 先改写会把 AGENTS.md 里的旧版托管行变成"工作区添加行", 让它们跨过同步留在文件里):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" rewrite-path examples/exp_spec exp/exp_spec
```

     `relocate` 在两边都存在时拒绝(先手工合并), 源不存在时回 `nothing`; `rewrite-path` 把工作区文档里的路径引用改成新路径(`scripts/` 与 `plan/base/` 不触碰, 后者不可改写)。被忽略的文件不在扫描范围内。
  5. **退役四个旧模块**(机械, 幂等; 依次执行):

```bash
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module tests
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module examples
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module data
bash "$PLUGIN_ROOT/skills/agentspace-update/scripts/update-assets.sh" "$PROJECT_ROOT" retire-module utils
```

     每个模块三种结果: `retired <name>`(空模块, 入口文件与目录已删除) · `kept <name> (holds content …)`(有内容: 原样保留, 并自动在 `register.md` 追加一行把它登记为工作区模块) · `already gone` / `kept … already registered`(已经处理过)。**`kept` 是预期结果, 不是失败**: 说明这个工作区真的在用这个模块, 在迁移台账里记 `applied (kept)`。对 `examples` 要先跑第 4 步, 否则 `examples/exp_spec/` 会让它被判为有内容。
  6. **AGENTS.md 之外引用被退役路径的文档**(由你执行): 按下面的映射表逐条判断 — 引用的东西搬走了就改成新路径(第 4 步已经机械改写了 `examples/exp_spec` 的路径引用); 引用的模块被保留(kept)则原样不动; 引用的模块被移除时删掉或改成描述性的措辞。**`plan/base/` 里的基准计划永不改写** — 它们是不可变历史, 映射表就是永久解释。`plan/base/` 之外的旧路径引用由第 4 步机械改写(plan 文档、iteration readme、notes 同样被改写, 引用保持可达; 映射表是永久对照), 本步只处理映射表里其余模块级引用: 被 kept 的模块原样不动, 被移除的模块删掉或改成不写出旧路径的描述性措辞。
  7. **台账路径映射表**(永久记录, 供阅读历史文档时对照):

     | 旧路径 | 新位置 |
     | --- | --- |
     | `examples/exp_spec/exp_NNNN/` | `exp/exp_spec/exp_NNNN/` |
     | `tests.md` 的 `## 实验环境` 表 | `env.md` 的 `## 实验环境` 表 |
     | `tests.md` 的 `## 测试脚本` 表 / `tests/` | 代码仓库(测试脚本与代码一起版本化) |
     | `examples.md` + `examples/` | 代码仓库(可复用的配置与代码一起版本化) |
     | `data.md` + `data/` | 保留(按需模块; 空则移除) |
     | `utils.md` + `utils/` | 保留(按需模块; 空则移除) |

  8. **校验**: 6.7 的命令带两份基线各一个 `--synced`, 并带下面这行退役路径(只保留本工作区真的退役了的那些 — 例: `examples` 被 kept 时不要去 `--retired examples.md`):

     Retired paths: `examples/exp_spec` `tests.md` `tests/` `examples.md` `examples/`

     期望 `retired_refs: 0` 与 `new_broken_links: 0`; 有残留即按 6.7 的指引处理后再跑。
  9. 插件侧(skill 文本、README、模板、架构快照)随插件发布, 工作区无需操作。

### [Addition] 决策表、运行记录与组织提示
- **What**: AGENTS.md 的模块节改为"东西放哪"的决策表(11 行: 任务 / 代码变更 / 登记实验 / 运行 / 环境 / 教训 / 共享输入 / 台账感知工具 / 配置与测试脚本 / 工作区模块 / 会话交接)加四个小节("plan and iterations"、"exp"、"env, data and utils"、"notes, register and handoff"), 常驻体积仍受 12 KB 预算约束; `templates/iteration-readme.md` 在"环境"与"结果"之间新增"运行记录"表(轮次 / 参数与配置 / 结果 / 运行目录), 约定一次运行一个 `data/runs/r<N>/` 目录, 输入与产出放在一起; doctor 新增 `[18] organization hints`: `data/`、`utils/` 顶层散放的提示与"没有 runs/ 却散放文件"的提示, 全部是 `[hint]` 行, **永不计入问题、永不改变退出码**, 换行前照常绿。
- **Why**: 模块一多, "这个内容到底放哪"就散落在十段描述里, 决策表把判断依据放在一处; 运行(一组参数 → 一组结果)此前只能靠自由叙述记录, 报告与复现都难找。
- **Migration**: AGENTS.md 与模板随本版的同步指令 / 步骤 8a 更新; doctor 随 8a 替换。既有 iteration readme 不追改(它们的运行记录留作自由叙述); 新开的 iteration 从模板拿到新表。

### [Fix] 迁移工具与测试
- **What**: `update-assets.sh` 新增 `seed <rel>`(从资产播种内容入口文件, 已存在即 no-op)与 `retire-module <name>`(空即移除, 有内容则保留并在 `register.md` 登记为工作区模块; 结果行 `retired` / `kept` / `already`), 两者与 `relocate` 的提交清单只列被移动或被删除的**已跟踪文件**(目录不再是清单里的路径 — 被搬走的目录不存在, `git add` 会整条拒绝), 模块"是否有内容"用新助手 `as_content_rows` 判定(表头、分隔行与只有标签+占位注释的模板行都不算内容), 目录一侧用 `as_module_paths` 按"条目"判定(软链、空运行目录、只有 `.gitkeep` 的子树都算内容, 判定失败即拒绝, 绝不 `rm -rf`); `retire-module` 移除空模块时一并删掉它的 `register.md` 行、并刷新那行插件自带的 `示例:` 指引(工作区继承的旧行不再引用被移除的模块), `optional-module.sh disable` 同样清掉自己登记的 `register.md` 行; `seed` 只接受顶层入口文件, 拒绝 `AGENTS.md`(它由 `sync-agents-md` 按基线同步); `relocate` 同时把未跟踪但未被忽略的目标文件写进清单(源目录里已跟踪的文件才记删除); `rewrite-path` 无命中时明确回 `nothing`; 演练工具接受这些结果行并把它们当作机械动词执行; verify-release 的轻量资产契约、status 的自维表清单、expand-light 的模块清单随分类体系同步; 模板与 `register.md` 里对 `tests.md` / `examples/` 的示例引用同步更新; 新增 t47(引用完整性迁移: 带历史文档、登记实验与四个旧模块的工作区跑完整迁移, 校验断链零增量与退役引用清零、kept 模块不丢文件、基准计划零改写、迁移可重跑)与 t48(模块内容判定与台账形状: 行计数矩阵、软链/空运行目录/`.gitkeep` 子树保留、单半模块的 doctor 契约、`as_insert_row` 的 CRLF/尾随空白/缺节形状、`relocate` 清单只列文件、`retire-module --dry-run` 不落盘、禁用与退役的 `register.md` 行清理、`示例:` 行刷新、`seed` 守卫), 既有测试按新路径与新文件清单重钉。
- **Why**: 迁移要是靠 agent 手改, 演练就没法证明它可执行; 退役路径与断链是这次大删减最真实的风险。迁移顺序也有约束: 引用改写必须排在 AGENTS.md 同步之后 — 先把旧版托管行里的路径改掉, 它们就不再匹配基线, 会被当成工作区添加行跨过同步留在文件里(本版的 t47 与演练都覆盖了这个顺序)。
- **Migration**: 开发工具与测试, 工作区无需操作。
