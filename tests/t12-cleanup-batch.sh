#!/usr/bin/env bash
# t12: doctor [12] register module consistency (report-only, no --fix) and
# close-iteration records host SHAs for diff replay (no gitignored patch files).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t12)"
WS="$SB/AGENTSPACE"
DOC="$WS/scripts/doctor.sh"
REG="$WS/scripts/register-module.sh"
NEWP="$WS/scripts/new-plan.sh"
NEWI="$WS/scripts/new-iteration.sh"
CLOSE="$WS/scripts/close-iteration.sh"

mc() { git -C "$WS" add -A >/dev/null 2>&1; git -C "$WS" commit -qm "test: t12 milestone" >/dev/null 2>&1 || true; }

# --- [12] register consistency: registered module = NAME.md + NAME/ ---
bash "$REG" "visual" "可视化工具" >/dev/null 2>&1
mc
assert_ok bash "$DOC"                       # pair intact → green
rm -rf "$WS/visual"
mc
# a registered module owns at least one half: --adopt and retire-module keep
# modules whose directory outlived its entry file (and the reverse), so a
# directory-only module is a valid registered state
assert_ok bash "$DOC"
rm "$WS/visual.md"
OUT="$(bash "$DOC" 2>&1 || true)"
assert_output_contains "$OUT" "module visual has neither visual.md nor visual/"
OUT="$(bash "$DOC" --fix 2>&1 || true)"
assert_output_contains "$OUT" "module visual has neither"   # report-only: --fix must not repair
mkdir "$WS/visual" && : > "$WS/visual.md"           # manual restore
mc
assert_ok bash "$DOC"
# malformed name (hand-edit artifact)
awk '{ print; if (index($0, "| visual |")) print "| Bad Name | x | [Bad Name.md](Bad Name.md) | 2026-08-05 |" }' "$WS/register.md" > "$WS/register.md.tmp" && mv "$WS/register.md.tmp" "$WS/register.md"
OUT="$(bash "$DOC" 2>&1 || true)"
assert_output_contains "$OUT" "malformed module name"
grep -vF "| Bad Name |" "$WS/register.md" > "$WS/register.md.tmp" && mv "$WS/register.md.tmp" "$WS/register.md"
mc
assert_ok bash "$DOC"

# --- close-iteration: host SHAs recorded, diff replayed, no gitignored patch ---
make_plan_ready "$WS" "diff replay test plan" dev
PLAN="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$PLAN" >/dev/null
bash "$NEWI" "$PLAN" "diff replay test" >/dev/null 2>&1
ITER="$(ls -d "$WS"/iterations/iteration_[0-9]* | sort | tail -1 | xargs basename | sed 's/iteration_//')"
README="$WS/iterations/iteration_$ITER/readme.md"
START="$(grep '^> host start commit: ' "$README" | head -1 | sed 's/^> host start commit: //')"
printf 'host change for diff\n' >> "$SB/AGENTS.md"
git -C "$SB" add -A >/dev/null 2>&1
git -C "$SB" -c user.name=test -c user.email=test@test commit -qm "test: host change" >/dev/null 2>&1
END="$(git -C "$SB" rev-parse --short HEAD)"
python3 - "$README" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("<!-- metrics / conclusion; required before closing the iteration -->", "metric: diff replayable")
open(p, "w").write(s)
PYEOF
OUT="$(bash "$CLOSE" "$ITER" "diff replayable" 2>&1)"
assert_output_contains "$OUT" "progress.md updated"
[ ! -e "$WS/iterations/iteration_$ITER/data" ] || fail "close must not create gitignored data/ patches"
grep -q "^> host end commit: $END" "$README" || fail "host end SHA not recorded in readme"
assert_contains "$PKG/progress.md" "closed: diff replayable"
DIFF_TXT="$(git -C "$SB" diff "$START".."$END")"
assert_output_contains "$DIFF_TXT" "host change for diff"
mc
assert_ok bash "$DOC"

rm -rf "$SB"
echo "PASS t12"
