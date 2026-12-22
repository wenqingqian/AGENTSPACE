#!/usr/bin/env bash
# t39: init-light v2 — plan-only workspace, dev-plan/exp-plan packages, no
# exp/base modules, guarded module scripts, repo gate, idempotent init and
# light-to-full expansion.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

LIGHT_INIT="$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh"
FULL_ASSETS="$REPO/skills/agentspace-init/assets/agentspace"

SB="$(mktemp -d "/tmp/as-test-t39-XXXXXX")" || exit 1
mkdir -p "$SB/project"
WS="$SB/project/AGENTSPACE"

set +e
OUT="$(cd "$SB/project" && bash "$LIGHT_INIT" 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "init-light exited $rc: $OUT"
assert_output_contains "$OUT" "== AGENTSPACE initialized (light — plan module only) =="

for f in AGENTS.md plan.md plan/index.md .gitignore .agentspace-version.json \
         .agentspace-architecture.json .agentspace-repos .agentspace-whitelist; do
  [ -f "$WS/$f" ] || fail "light workspace missing $f"
done
for d in plan/todo plan/done scripts templates; do
  [ -d "$WS/$d" ] || fail "light workspace missing $d/"
done
for f in plan/todo/.gitkeep plan/done/.gitkeep; do
  [ -f "$WS/$f" ] || fail "light workspace missing $f"
done
for f in iterations.md iterations/index.md env.md notes.md register.md handoff/index.md data.md utils.md exp.md; do
  [ ! -e "$WS/$f" ] || fail "light workspace must NOT contain $f"
done
for d in plan/base iterations exp data examples utils tests notes handoff; do
  [ ! -e "$WS/$d" ] || fail "light workspace must NOT contain $d/"
done
[ "$(ls "$WS/scripts"/*.sh | wc -l | tr -d ' ')" = "$(ls "$FULL_ASSETS/scripts"/*.sh | wc -l | tr -d ' ')" ] \
  || fail "scripts/ tree is not the full set"
[ "$(ls "$WS/templates"/*.md | wc -l | tr -d ' ')" = "$(ls "$FULL_ASSETS/templates"/*.md | wc -l | tr -d ' ')" ] \
  || fail "templates/ tree is not the full set"
[ ! -e "$WS/scripts/new-exp.sh" ] && [ ! -e "$WS/scripts/new-base-plan.sh" ] \
  || fail "removed 1.x scripts shipped in v2"

assert_contains "$WS/AGENTS.md" "## agentspace edition"
grep -A1 '^## agentspace edition$' "$WS/AGENTS.md" | grep -qx 'light' || fail "edition block value is not 'light'"
assert_contains "$WS/AGENTS.md" "### Uninitialized modules (light workspace)"
python3 - "$WS/.agentspace-architecture.json" <<'EOF' || fail "light architecture contract"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["modules"] == ["plan"], d["modules"]
assert "iterations.md" not in d["files"] and "exp.md" not in d["files"]
assert "scripts/lib.sh" in d["files"] and "plan/index.md" in d["files"]
assert d["files"]["plan.md"]["sections"]["Todo"]["columns"] == ["ID", "Kind", "Plan", "Status", "Created", "Link"]
EOF

# Plan package lifecycle works without the other modules.
make_plan_ready "$WS" "first light plan" dev
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
OUT="$(bash "$WS/scripts/start-plan.sh" "$ID" 2>&1)" || fail "start-plan failed: $OUT"
assert_output_contains "$OUT" "plan:$ID active"
python3 - "$PKG/progress.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | light done |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- light done")
p.write_text(s)
EOF
OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "light done" 2>&1)" || fail "complete-plan failed: $OUT"
assert_output_contains "$OUT" "light workspace has no notes module"
assert_output_contains "$OUT" "ledger committed:"
[ -d "$WS/plan/done/$(basename "$PKG")" ] || fail "plan package not moved to done/"
[ ! -e "$WS/notes.md" ] || fail "notes.md must stay absent"

REFUSE_MSG="module is not available in a light workspace (plan module only); run /agentspace-update to expand to the full workspace first"
for cmd in "new-iteration.sh 0001 iteration body" \
           "close-iteration.sh 0001 result" \
           "register-module.sh viz visuals" \
           "handoff.sh --list"; do
  set +e
  OUT="$(bash "$WS/scripts/"$cmd 2>&1)"
  rc=$?
  set -e
  [ "$rc" -ne 0 ] || fail "module script must refuse in light workspace: $cmd"
  assert_output_contains "$OUT" "$REFUSE_MSG"
done
[ ! -e "$WS/iterations.md" ] && [ ! -e "$WS/register.md" ] || fail "refused script created module files"

mkdir "$SB/keyrepo" && git -C "$SB/keyrepo" init -q -b main
git -C "$SB/keyrepo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
assert_ok bash "$WS/scripts/repos.sh" --add "$SB/keyrepo"
echo "hello" > "$SB/keyrepo/a.txt"
git -C "$SB/keyrepo" add a.txt
LEAK_MSG="$(printf 'plan: %04d leak' 1)"
assert_fails bash "$WS/scripts/commit-check.sh" "$SB/keyrepo" "$LEAK_MSG"
assert_ok bash "$WS/scripts/commit-check.sh" "$SB/keyrepo" "add a file"

git -C "$WS" add -A -- . && git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "milestone: light plan cycle" || true
assert_ok bash "$WS/scripts/doctor.sh"
OUT="$(bash "$WS/scripts/status.sh" 2>&1)"
assert_output_contains "$OUT" "next: plan 0002"

set +e
OUT="$(cd "$SB/project" && bash "$LIGHT_INIT" 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "re-init must exit 0"
assert_output_contains "$OUT" "already exists"

git -C "$WS" tag pre-update-v2.0.0 HEAD
OUT="$(bash "$REPO/skills/agentspace-update/scripts/update-assets.sh" "$SB/project" expand-light 2>&1)" \
  || fail "expand-light failed: $OUT"
assert_output_contains "$OUT" "created iterations.md"
[ -f "$WS/iterations.md" ] && [ -f "$WS/env.md" ] && [ -f "$WS/notes.md" ] && [ -f "$WS/register.md" ] \
  || fail "expand-light did not install the full module set"
[ -d "$WS/handoff" ] || fail "expand-light did not create handoff/"
[ ! -e "$WS/exp" ] && [ ! -e "$WS/exp.md" ] && [ ! -e "$WS/plan/base" ] \
  || fail "expand-light created a removed 1.x module"
[ ! -e "$WS/data" ] && [ ! -e "$WS/examples" ] && [ ! -e "$WS/tests" ] \
  || fail "expand-light created a retired or on-demand module"
git -C "$WS" add -A -- . && git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "milestone: light-to-full expansion" || true

make_plan_ready "$WS" "post expansion plan" dev
PLAN2="$READY_PLAN_ID"
PKG2="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$PLAN2" >/dev/null
OUT="$(bash "$WS/scripts/new-iteration.sh" "$PLAN2" "first iteration" 2>&1)" || fail "new-iteration after expansion failed"
assert_output_contains "$OUT" "iteration_$(printf '%04d' 1) created"
ITERF="$WS/iterations/iteration_$(printf '%04d' 1)/readme.md"
python3 - "$ITERF" <<'EOF'
import re
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = re.sub(r"<!-- session-resume block:.*?-->", "resume block updated", s, flags=re.S)
open(p, "w", encoding="utf-8").write(s)
EOF
git -C "$WS" add -A -- . && git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "milestone: first iteration" || true
assert_ok bash "$WS/scripts/doctor.sh"

rm -rf "$SB"
echo "PASS t39"
