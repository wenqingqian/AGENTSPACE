#!/usr/bin/env bash
# t47: end-to-end migration of a lived-in v1.7.2 workspace to the current
# schema — the reference-integrity protocol across both rework releases:
#   - a workspace with real content (a registered exp under examples/exp_spec/,
#     a kept examples module with a reusable config, filled user-owned sections,
#     historical plan/notes documents that reference the old paths, an immutable
#     base plan that references them too) runs the changelog's migration:
#     seed env.md, relocate + rewrite-path examples/exp_spec, the AGENTS.md sync
#     from the v1.7.2 baselines, the v1.7.4 rename-schema and retire-module for
#     the four old modules
#   - empty modules are removed; a module that holds content is kept and
#     registered as a workspace module — not one file is lost
#   - the structural schema reaches the English contracts (headings, table
#     headers, status cells) while the immutable base plan keeps its old wording
#   - judgeable prose references are rewritten (env.md), the immutable base plan
#     is never touched (reported as retired_ref_immutable, not a failure), and
#     the verifier ends with zero new broken links and zero retired references
set -euo pipefail
. "$(dirname "$0")/lib.sh"

OLD_REF=748f42d   # v1.7.2, the last release before the taxonomy rework
SB="$(mktemp -d /tmp/as-test-t47-XXXXXX)" || fail "mktemp"
PROJ="$SB/project"
WS="$PROJ/AGENTSPACE"
UPD="$REPO/skills/agentspace-update/scripts"
V12="$REPO/skills/agentspace-update/versions/v1.7.2"

# --- 1. sandbox: a v1.7.2 workspace, from that release's own assets ---------
mkdir -p "$SB/old" "$PROJ"
git -C "$REPO" archive "$OLD_REF" skills/agentspace-init | tar -x -C "$SB/old" 2>/dev/null \
  || fail "cannot extract the v1.7.2 init from $OLD_REF"
( cd "$PROJ" && bash "$SB/old/skills/agentspace-init/scripts/init-agentspace.sh" >/dev/null 2>&1 ) \
  || fail "the v1.7.2 init script failed"
rm -rf "$SB/old"
V_OLD="$(grep -o '"version": "[^"]*"' "$WS/.agentspace-version.json" | head -1 | grep -o '[0-9.]*')"
[ "$V_OLD" = 1.7.2 ] || fail "fixture broken: old assets carry v$V_OLD"
# bookkeeping ids are built at runtime (a realized id in the tree would trip
# the commit gate and verify-release [12])
PID="$(printf '%04d' 1)"
XD="exp_${PID}"
gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }
TAG="pre-update-v$V_OLD"

# --- 2. lived-in: a registered exp, a kept examples module, prose that cites
#        the old paths, filled user-owned sections, an immutable base plan ----
( cd "$WS" && bash scripts/new-plan.sh "historical plan" >/dev/null ) || fail "new-plan (v1.7.2 asset) failed"
( cd "$WS" && bash scripts/new-exp.sh "pilot run" --plan "$PID" >/dev/null ) || fail "new-exp (v1.7.2 asset) failed"
printf 'iters: 10\n' > "$WS/examples/exp_spec/$XD/config.yaml"
printf 'bs: 256\n' > "$WS/examples/resnet50.yaml"
# tests.md stays template-only apart from its environment row (which moves out
# before the module is retired), so the module itself ends up empty
python3 - "$WS/tests.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("| conda 环境 | <!-- 如 py310-torch2.3 --> |", "| conda 环境 | py310-torch2.3 |")
open(p, "w", encoding="utf-8").write(s)
EOF
PLAN_DOC="$(ls "$WS"/plan/todo/"$PID"-*.md)"
printf '\n配置在 `examples/exp_spec/%s/`, 环境见 `tests.md`。\n' "$XD" >> "$PLAN_DOC"
{
  printf '# Environment note\n\n> 来源: plan:%s\n\n' "$PID"
  printf 'The environment table lived in the retired tests module before the rework.\n'
} > "$WS/notes/environment.md"
printf '| Environment note | env | env.md replaced the old environment file | plan:%s | 2026-11-25 | [notes/environment.md](notes/environment.md) |\n' "$PID" >> "$WS/notes.md"
# a real base plan, activated with the old-path reference inside it (the file is
# immutable from activation on — the migration must never touch it)
( cd "$WS" && bash scripts/new-base-plan.sh "anchor direction" >/dev/null ) || fail "new-base-plan failed"
BASEF="$(ls "$WS"/plan/base/"$PID"-*.md)"
printf '\n- configs stay under `examples/exp_spec/` (immutable record)\n' >> "$BASEF"
python3 - "$BASEF" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = re.sub(r"<!-- 方向: 这个基准锚定什么方向.*?-->", "Anchor: taxonomy migration.", s, flags=re.S)
open(p, "w", encoding="utf-8").write(s)
EOF
( cd "$WS" && bash scripts/activate-base-plan.sh "$PID" >/dev/null ) || fail "activate-base-plan failed"
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## Project Overview")
j = s.index("\n", i) + 1
s = s[:j] + "\nThis workspace tests the taxonomy migration.\n" + s[j:]
open(p, "w", encoding="utf-8").write(s)
EOF
commit_all "v1.7.2 workspace with content"
gc tag "$TAG" >/dev/null

# --- 3. the changelog's migration, in its order -----------------------------
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" replace 2>&1 )" || fail "8a replace failed: $MIG"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" seed env.md 2>&1 )" || fail "seed env.md failed: $MIG"
assert_output_contains "$MIG" "created env.md"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" relocate examples/exp_spec exp/exp_spec 2>&1 )" || fail "relocate failed: $MIG"
assert_output_contains "$MIG" "relocated examples/exp_spec -> exp/exp_spec"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" sync-agents-md \
  --baseline "$V12/agents-md-full.md" --baseline "$V12/agents-md-light.md" 2>&1 )" || fail "sync failed: $MIG"
assert_output_contains "$MIG" "CHANGED AGENTS.md"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" rewrite-path examples/exp_spec exp/exp_spec 2>&1 )" || fail "rewrite-path failed: $MIG"
assert_output_contains "$MIG" "rewritten plan/todo/"

# the changelog's agent step: the environment rows leave tests.md for env.md
python3 - "$WS/tests.md" "$WS/env.md" <<'EOF'
import sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src, encoding="utf-8").read()
assert "| conda 环境 | py310-torch2.3 |" in s
s = s.replace("| conda 环境 | py310-torch2.3 |", "| conda 环境 | <!-- 如 py310-torch2.3 --> |")
open(src, "w", encoding="utf-8").write(s)
d = open(dst, encoding="utf-8").read()
assert "| conda env | <!-- e.g. py310-torch2.3 --> |" in d
d = d.replace("| conda env | <!-- e.g. py310-torch2.3 --> |", "| conda env | py310-torch2.3 |")
open(dst, "w", encoding="utf-8").write(d)
EOF

# the installed scripts carry the v1.7.4 English schema constants, so the
# mechanical rename runs here — before the taxonomy retirements that write the
# registry section (the immutable plan/base/ files are skipped by design)
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" rename-schema 2>&1 )" || fail "rename-schema failed: $MIG"
assert_output_contains "$MIG" "renamed register.md"
assert_output_contains "$MIG" "renamed plan.md"
assert_output_contains "$MIG" "renamed exp.md"
assert_output_contains "$MIG" "CHANGED register.md"
assert_not_contains "$WS/register.md" "## 已注册模块"
assert_contains "$WS/register.md" "## Registered modules"

MIG="$( bash "$UPD/update-assets.sh" "$PROJ" retire-module tests 2>&1 )" || fail "retire-module tests failed: $MIG"
assert_output_contains "$MIG" "retired tests"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" retire-module examples 2>&1 )" || fail "retire-module examples failed: $MIG"
assert_output_contains "$MIG" "kept examples (holds content"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" retire-module data 2>&1 )" || fail "retire-module data failed: $MIG"
assert_output_contains "$MIG" "retired data"
MIG="$( bash "$UPD/update-assets.sh" "$PROJ" retire-module utils 2>&1 )" || fail "retire-module utils failed: $MIG"
assert_output_contains "$MIG" "retired utils"
# idempotence: running the whole set again changes nothing (the first run's
# output is still uncommitted at this point, so compare state, not cleanliness)
STATE1="$(git -C "$WS" status --porcelain)"
MIG2="$( bash "$UPD/update-assets.sh" "$PROJ" seed env.md 2>&1; \
         bash "$UPD/update-assets.sh" "$PROJ" relocate examples/exp_spec exp/exp_spec 2>&1; \
         bash "$UPD/update-assets.sh" "$PROJ" rename-schema 2>&1; \
         bash "$UPD/update-assets.sh" "$PROJ" retire-module tests 2>&1; \
         bash "$UPD/update-assets.sh" "$PROJ" retire-module examples 2>&1 )" || fail "the second run failed: $MIG2"
assert_output_contains "$MIG2" "already env.md"
assert_output_contains "$MIG2" "already exp/exp_spec"
assert_output_contains "$MIG2" "nothing"
assert_output_contains "$MIG2" "already gone tests"
assert_output_contains "$MIG2" "already registered"
assert_output_not_contains "$MIG2" "CHANGED"
STATE2="$(git -C "$WS" status --porcelain)"
[ "$STATE1" = "$STATE2" ] || fail "the idempotent second run changed the tree:
$(printf '%s\n' "$STATE1" | diff - "$STATE2" || true)"
# the note that recorded where the environment table used to live follows the
# move (the retired path literal is dropped, the history stays true)
python3 - "$WS/notes/environment.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace(
    "The environment table lived in the retired tests module before the rework.",
    "The environment table lives in `env.md` (moved out of the retired tests module in the taxonomy rework).")
open(p, "w", encoding="utf-8").write(s)
EOF
# the kept examples module's prose cites the retired tests module: the agent's
# judgement step rewrites it (the module itself stays — only its wording follows)
python3 - "$WS/examples.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("供 tests/ 中的测试脚本引用", "供代码仓库中的测试脚本引用")
s = s.replace("tests/ 放入口脚本(如何跑), examples/ 放配置(用什么参数跑)。",
              "入口脚本与配置随代码仓库版本化; examples/ 只存本模块自己的配置与说明。")
open(p, "w", encoding="utf-8").write(s)
EOF
# the plan document's prose reference (the agent's judgement step): the
# environment moved, the path follows
python3 - "$WS/plan/todo/0001-historical-plan.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read().replace("`tests.md`", "`env.md`")
open(p, "w", encoding="utf-8").write(s)
EOF
bash "$UPD/update-version.sh" "$PROJ" 1.7.4 >/dev/null || fail "update-version.sh failed"
cp "$REPO/skills/agentspace-update/versions/v1.7.4/architecture.json" "$WS/.agentspace-architecture.json"

# --- 4. content integrity ---------------------------------------------------
[ -f "$WS/env.md" ] || fail "env.md was not seeded"
assert_contains "$WS/env.md" "py310-torch2.3"
[ -f "$WS/exp/exp_spec/$XD/config.yaml" ] || fail "the exp configs did not move under exp/"
[ ! -e "$WS/examples/exp_spec" ] || fail "examples/exp_spec survived the relocation"
[ -f "$WS/examples/resnet50.yaml" ] || fail "the kept examples module lost its file"
[ -f "$WS/examples.md" ] || fail "the kept examples module lost its entry file"
[ ! -e "$WS/tests.md" ] && [ ! -e "$WS/tests" ] || fail "the empty tests module was not retired"
[ ! -e "$WS/data.md" ] && [ ! -e "$WS/data" ] || fail "the empty data module was not retired"
[ ! -e "$WS/utils.md" ] && [ ! -e "$WS/utils" ] || fail "the empty utils module was not retired"
assert_contains "$WS/register.md" "| examples |"
assert_contains "$PLAN_DOC" "exp/exp_spec/$XD/"
assert_not_contains "$PLAN_DOC" "examples/exp_spec"
assert_contains "$BASEF" "examples/exp_spec"                              # immutable: never rewritten
assert_contains "$WS/notes/environment.md" "env.md"                          # the prose reference followed
assert_contains "$WS/exp/index.md" "| $PID |"                                  # the exp still has its index row
[ -d "$WS/exp/exp_data/$XD" ] || fail "the exp's local record dir is gone"
# the structural schema reached the English contracts
assert_contains "$WS/plan.md" "## Done (last 10)"
assert_contains "$WS/plan.md" "## Base plans"
assert_contains "$WS/plan.md" "| active |"
assert_contains "$PLAN_DOC" "## Result"
assert_contains "$PLAN_DOC" "## Goal"
assert_contains "$WS/exp.md" "## Recently done (last 10)"
assert_contains "$WS/exp.md" "## Doing"
assert_contains "$WS/env.md" "## Experiment environment"
assert_contains "$WS/env.md" "| conda env | py310-torch2.3 |"
assert_contains "$WS/register.md" "## Registered modules"
assert_contains "$WS/register.md" "| Module | Purpose | Entry | Registered |"
EXP_MANUAL="$(ls "$WS"/exp/todo/"$XD"-*.md 2>/dev/null | head -1 || true)"
[ -n "$EXP_MANUAL" ] || fail "the exp manual is gone"
assert_contains "$EXP_MANUAL" "> Status: todo"
assert_contains "$EXP_MANUAL" "## Rounds"
assert_contains "$EXP_MANUAL" "## Data artifacts"
assert_contains "$EXP_MANUAL" "## Log"
# the immutable base plan keeps its old wording (rename-schema skips plan/base)
assert_contains "$BASEF" "## 方向"
assert_contains "$BASEF" "> 创建:"
# the user-owned section written before the migration survives it
assert_contains "$WS/AGENTS.md" "This workspace tests the taxonomy migration."
assert_contains "$WS/AGENTS.md" "### env, data and utils — environment and on-demand modules"

# --- 5. verification: zero new broken links, zero retired references --------
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$PROJ" 1.7.4 "$TAG" \
  --synced "$V12/agents-md-full.md" --synced "$V12/agents-md-light.md" \
  --retired examples/exp_spec tests.md tests/ \
            "## 已注册模块" "## 结果" "## 轮次" "> 示例:" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS after the migration: $VER"
assert_output_contains "$VER" "new_broken_links: 0"
assert_output_contains "$VER" "retired_refs: 0"
assert_output_contains "$VER" "retired_ref_immutable"   # the base plan's old reference is recorded, not a failure
assert_output_contains "$VER" "sync_dropped_refs: 0"
assert_output_contains "$VER" "sync_missing_refs: 0"
assert_output_contains "$VER" "VERIFY: PASS"

# --- 6. the migration commit and a healthy workspace ------------------------
gc add -A >/dev/null && gc commit -qm "update: v1.7.2 -> current taxonomy + schema migration" >/dev/null
DR="$(bash "$WS/scripts/doctor.sh" 2>/dev/null | tail -1 || true)"
[ "$DR" = "Workspace consistent ✓" ] || fail "doctor after the migration: $DR"
ST="$(bash "$WS/scripts/status.sh" 2>/dev/null || true)"
assert_output_contains "$ST" "# AGENTSPACE Status"

rm -rf "$SB"
echo "PASS t47"
