#!/usr/bin/env bash
# t57: audit-feedback fix pack (v1.8.3) — doctor prints a snapshot header and
# groups dirty files by owner; the default external-ref scan ignores the
# gitignored data trees while --data-links aggregates absolute data symlinks;
# mode --list ignores blank/comment lines; complete-plan refuses while a linked
# iteration is in progress; base-plan and register-module print a commit hint.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t57)"
WS="$SB/AGENTSPACE"
cd "$WS"

# --- 1) snapshot header: clean vs dirty ------------------------------------
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "snapshot: HEAD "
assert_output_contains "$OUT" " clean · "
printf 'probe\n' > scratch.txt
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "snapshot: HEAD "
assert_output_contains "$OUT" "dirty 1 file(s)"
rm -f scratch.txt

# --- 2) dirty owner grouping ----------------------------------------------
OUT_PLAN="$(bash scripts/new-plan.sh "owner probe")"
PID="$(printf '%s' "$OUT_PLAN" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
[ -n "$PID" ] || fail "new-plan produced no id"
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "dirty owners:"
assert_output_contains "$OUT" "plan:$PID"

# --- 3) data symlinks: pruned by default, aggregated by --data-links -------
EID="$(printf '%04d' 1)"
EXPD="exp/exp_data/exp_$EID"
mkdir -p "$EXPD/source/checkpoints/iter_1"
ln -s "/workspace/sga_framework/AGENTSPACE/exp/exp_data/exp_$EID/source/checkpoints/iter_1" \
  "$EXPD/staging_abs"
ln -s source/checkpoints/iter_1 "$EXPD/staging_rel"
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_not_contains "$OUT" "staging_abs"
assert_output_not_contains "$OUT" "/workspace/sga_framework"
OUT_DL="$(bash scripts/doctor.sh --data-links 2>&1 || true)"
assert_output_contains "$OUT_DL" "[22] data symlinks"
assert_output_contains "$OUT_DL" "1 absolute data symlink(s)"
assert_output_contains "$OUT_DL" "exp/exp_data/exp_$EID: 1 link(s)"
assert_output_contains "$OUT_DL" "sample: exp/exp_data/exp_$EID/staging_abs -> /workspace/sga_framework"
assert_output_not_contains "$OUT_DL" "staging_rel"
rm -rf "$EXPD"

# --- 4) mode --list ignores comments and blank lines -----------------------
printf '# managed by hand\n\n/workspace/example\n' > .agentspace-whitelist
OUT="$(bash scripts/mode.sh --list 2>&1)"
assert_output_contains "$OUT" "whitelist (1 entries):"
rm -f .agentspace-whitelist

# --- 5) complete-plan refuses while a linked iteration is in progress ------
OUT="$(bash scripts/new-plan.sh "child gate probe")"
CPID="$(printf '%s' "$OUT" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
OUT="$(bash scripts/new-iteration.sh "$CPID" "child gate iteration")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
python3 - "$WS/plan/todo/${CPID}-child-gate-probe.md" "$WS/iterations/iteration_$IID/readme.md" <<'EOF'
import sys
plan, readme = sys.argv[1], sys.argv[2]
for p, text in ((plan, "结论: child gate"), (readme, "指标: child gate")):
    s = open(p, encoding="utf-8").read()
    s = s.replace("<!-- Fill in when done: one-line conclusion", text)
    s = s.replace("<!-- metrics / conclusion; required before closing the iteration -->", text)
    open(p, "w", encoding="utf-8").write(s)
EOF
OUT_REFUSE="$(bash scripts/complete-plan.sh "$CPID" done "must refuse" 2>&1 || true)"
assert_output_contains "$OUT_REFUSE" "still has 1 iteration(s) in the In progress table"
bash scripts/close-iteration.sh "$IID" "child gate closed" >/dev/null
OUT="$(bash scripts/complete-plan.sh "$CPID" done "child gate complete")"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"

# --- 6) base-plan and module scripts carry the milestone hint --------------
OUT="$(bash scripts/new-base-plan.sh "direction probe")"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
assert_output_contains "$OUT" "base plan: open base:"
BID="$(printf '%s' "$OUT" | grep -o 'base:[0-9]*' | head -1 | cut -d: -f2)"
python3 - "$WS/plan/base/${BID}-direction-probe.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("<!-- Direction: what direction this baseline anchors (one paragraph describing \"where to\", not \"how\") -->",
              "Direction: probe direction.")
open(p, "w", encoding="utf-8").write(s)
EOF
OUT="$(bash scripts/activate-base-plan.sh "$BID" 2>&1)"
assert_output_contains "$OUT" "base plan: activate base:$BID"
OUT="$(bash scripts/retire-base-plan.sh "$BID" voided "probe direction" 2>&1)"
assert_output_contains "$OUT" "base plan: retire base:$BID"
OUT="$(bash scripts/register-module.sh probe-mod "probe module")"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
assert_output_contains "$OUT" 'commit -m "module: register probe-mod"'

rm -rf "$SB"
echo "PASS t57"
