#!/usr/bin/env bash
# t37: content-based completion gates, v2 plan/iteration auto commits and
# commit/handoff regression checks.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t37)"
WS="$SB/AGENTSPACE"

fill_results() {
  python3 - "$1" "$2" <<'EOF'
import sys
p, txt = sys.argv[1], sys.argv[2]
s = open(p).read()
s = s.replace("<!-- metrics / conclusion; required before closing the iteration -->", txt)
open(p, "w").write(s)
EOF
}

make_plan_ready "$WS" "gate keeps comments" dev
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
OUT="$(bash "$WS/scripts/start-plan.sh" "$ID" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: start $ID" ] || fail "start-plan did not auto-commit with its message"

# Completion is blocked until progress records real evidence.
OUT2="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "x" 2>&1 || true)"
assert_output_contains "$OUT2" "done plan still has unchecked tasks"
assert_output_contains "$OUT2" "done plan requires pass for AC-1"

# Iteration content gates: comments only refuse; filled content with comments passes.
OUT="$(bash "$WS/scripts/new-iteration.sh" "$ID" "inline comment probe" 2>&1)"
assert_output_contains "$OUT" "appended Related iterations →"
assert_output_contains "$OUT" "ledger committed:"
IIDX="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
RX="$WS/iterations/iteration_$IIDX/readme.md"
assert_output_contains "$OUT" "progress.md"
assert_not_contains "$PKG/plan.md" "iteration_$IIDX"
OUT2="$(bash "$WS/scripts/close-iteration.sh" "$IIDX" "x" 2>&1 || true)"
assert_output_contains "$OUT2" "Results section is empty"
fill_results "$RX" "metric: inline comment ok"
bash "$WS/scripts/close-iteration.sh" "$IIDX" "inline comment close" || fail "close-iteration rejected a comment-kept fill"

# Complete the plan only after the agent-maintained evidence is filled.
python3 - "$PKG/progress.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | test output |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- gate criteria complete")
p.write_text(s)
EOF
OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "comment-kept fill" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: complete $ID" ] || fail "complete-plan did not auto-commit with its message"

# A new plan and iteration auto-commit and never touch plan.md.
make_plan_ready "$WS" "hint probe" dev
ID2="$READY_PLAN_ID"
PKG2="$READY_PLAN_PKG"
OUT="$(bash "$WS/scripts/new-plan.sh" "commit hint probe" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
NEW_PID="$(printf '%s' "$OUT" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: open $NEW_PID" ] || fail "new-plan did not auto-commit: $(git -C "$WS" log -1 --format=%s)"
bash "$WS/scripts/start-plan.sh" "$ID2" >/dev/null
BEFORE_HASH="$(python3 "$WS/scripts/plan-check.py" hash "$PKG2/plan.md")"
OUT="$(bash "$WS/scripts/new-iteration.sh" "$ID2" "hint and notice probe" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(python3 "$WS/scripts/plan-check.py" hash "$PKG2/plan.md")" = "$BEFORE_HASH" ] || fail "new-iteration modified plan.md"

# ============ 3. commit-check: empty staging + --commit mode ============
HOST="$SB"
bash "$WS/scripts/repos.sh" --add "$HOST" >/dev/null
CC="bash $WS/scripts/commit-check.sh $HOST"

# gate before stage is a precondition error (exit 3), never a PASS
printf 'x=1\n' > "$HOST/probe_module.py"
OUT="$($CC "feat: probe for empty staging refusal" 2>&1 || true)"
assert_output_contains "$OUT" "nothing staged"
$CC "feat: probe for empty staging refusal" >/dev/null 2>&1 && fail "empty staging passed the gate" || EC=$?
[ "${EC:-0}" = "3" ] || fail "empty staging must exit 3, got: ${EC:-unset}"

# P1-2: pure-deletion staging is real staging (no false "nothing staged")
printf 'z=3\n' > "$HOST/probe_third.py"
git -C "$HOST" add probe_third.py
git -C "$HOST" -c user.name=test -c user.email=test@test commit -qm "chore: seed for deletion" >/dev/null
git -C "$HOST" rm -q probe_third.py
$CC "chore: remove the deletion seed" >/dev/null 2>&1 && true || EC2=$?
[ "${EC2:-0}" = "0" ] || fail "pure-deletion staging hit the empty-staging precondition (exit ${EC2:-unset})"
git -C "$HOST" -c user.name=test -c user.email=test@test commit -qm "chore: remove the deletion seed" >/dev/null

# --commit mode: gated message and committed message are byte-identical
git -C "$HOST" add probe_module.py
MSG="feat(probe): exercise the commit mode of the gate"
OUT="$($CC --commit "$MSG")" || fail "--commit mode failed a clean gate"
assert_output_contains "$OUT" "committed: "
LAST="$(git -C "$HOST" log -1 --format=%B)"
[ "$LAST" = "$MSG" ] || fail "committed message drifted from the gated one"

# --commit mode with a banned message: blocked, nothing committed
printf 'y=2\n' > "$HOST/probe_second.py"
git -C "$HOST" add probe_second.py
BEFORE="$(git -C "$HOST" rev-list --count HEAD)"
BANNED_ID="$(printf 'plan:%04d' 1)"   # constructed at runtime — realized ids are gate-blocked
OUT="$($CC --commit "feat: references $BANNED_ID in the subject" 2>&1 || true)"
assert_output_contains "$OUT" "BLOCKED"
[ "$(git -C "$HOST" rev-list --count HEAD)" = "$BEFORE" ] || fail "a blocked --commit still committed"

# wrong arity: --commit without a message fails on usage (exit 3)
$CC --commit >/dev/null 2>&1 && fail "--commit without a message must fail" || UEC=$?
[ "${UEC:-0}" = "3" ] || fail "--commit arity error must exit 3, got: ${UEC:-unset}"

# ============ 4. handoff consume dumps content before destroying ============
bash "$WS/scripts/handoff.sh" --produce --name "t37 probe" --description "dump probe" >/dev/null
HF="$WS/handoff/handoff_t37_probe.md"
printf 'SECRET-MARKER-777\n' >> "$HF"
OUT="$(bash "$WS/scripts/handoff.sh" --consume --name "t37 probe")"
assert_output_contains "$OUT" "SECRET-MARKER-777"
[ ! -f "$HF" ] || fail "consumed handoff file survived"
assert_not_contains "$WS/handoff/index.md" "t37 probe"

# --keep also dumps content before marking
bash "$WS/scripts/handoff.sh" --produce --name "t37 keep" --description "keep probe" >/dev/null
HK="$WS/handoff/handoff_t37_keep.md"
printf 'KEEP-MARKER-888\n' >> "$HK"
OUT="$(bash "$WS/scripts/handoff.sh" --consume --keep --name "t37 keep")"
assert_output_contains "$OUT" "KEEP-MARKER-888"
grep -q "Status: kept" "$HK" || fail "--keep marker missing"

echo "t37: all assertions passed"
