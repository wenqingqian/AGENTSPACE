#!/usr/bin/env bash
# t52: v2 index links are relative to the index file, fix-index-links migrates
# a legacy root-relative target idempotently, and removed base-plan helpers do
# not ship.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t52)"
WS="$SB/AGENTSPACE"

make_plan_ready "$WS" "link test plan" dev
PID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
PNAME="$(basename "$PKG")"
PREL="plan/$PNAME"
assert_contains "$WS/plan.md" "$PREL/plan.md"
assert_contains "$WS/plan/index.md" "]($PNAME/plan.md)"
bash "$WS/scripts/start-plan.sh" "$PID" >/dev/null

OUT="$(bash "$WS/scripts/new-iteration.sh" "$PID" "link test iteration")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
assert_contains "$WS/iterations.md" "iterations/iteration_$IID/readme.md"
assert_contains "$WS/iterations/index.md" "](iteration_$IID/readme.md)"

# Convert the plan index link to the legacy root-relative spelling, then repair.
python3 - "$WS/plan/index.md" "$PREL" <<'EOF'
import sys
p, prel = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()
import sys
name = sys.argv[2].split("/")[-1]
s = s.replace("](" + name + "/plan.md)", "](plan/" + name + "/plan.md)", 1)
open(p, "w", encoding="utf-8").write(s)
EOF
OUT="$(bash "$WS/scripts/fix-index-links.sh")"
assert_output_contains "$OUT" "CHANGED plan/index.md"
assert_contains "$WS/plan/index.md" "]($PNAME/plan.md)"
OUT="$(bash "$WS/scripts/fix-index-links.sh")"
assert_output_contains "$OUT" "nothing"

[ ! -e "$WS/scripts/fix-plan-index.sh" ] || fail "removed base-plan helper shipped"
[ ! -e "$WS/scripts/new-base-plan.sh" ] || fail "removed base-plan script shipped"
[ ! -e "$WS/plan/base" ] || fail "removed plan/base directory exists"

rm -rf "$SB"
echo "PASS t52"
