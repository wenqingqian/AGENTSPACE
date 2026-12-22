#!/usr/bin/env bash
# t65: scripts/as.py unified Python core — direct as.py verbs and thin .sh
# wrappers produce equivalent results, auto-commit only their own paths,
# support --no-commit / --dry-run, expose list-plans --json, and interlock
# with bash lib.sh as_lock via the shared flock + .scripts.lock protocol.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t65)"
WS="$SB/AGENTSPACE"
AS="$WS/scripts/as.py"

python3 -c "import ast, sys; ast.parse(open(sys.argv[1], encoding='utf-8').read())" "$AS" || fail "as.py syntax invalid"

# --- 1. list-plans --json is valid JSON (read-only, no lock dir left) ---------
J0="$(python3 "$AS" list-plans --json)"
printf '%s' "$J0" | python3 -c "import json, sys; assert isinstance(json.load(sys.stdin)['plans'], list)"
[ ! -e "$WS/.scripts.lock" ] || fail "read-only list-plans left .scripts.lock"

# --- 2. start-plan via thin wrapper and via direct as.py ----------------------
make_plan_ready "$WS" "as start one" dev
P1="$READY_PLAN_ID"
OUT="$(bash "$WS/scripts/start-plan.sh" "$P1")"
assert_output_contains "$OUT" "plan:$P1 active"
assert_output_contains "$(bash "$WS/scripts/new-plan.sh" "as start two" >/dev/null && echo ok)" "ok"

make_plan_ready "$WS" "as start two direct" dev
P2="$READY_PLAN_ID"
OUT="$(python3 "$AS" start-plan "$P2" --json)"
printf '%s' "$OUT" | python3 -c "import json, sys; lines=sys.stdin.read().splitlines(); d=json.loads(lines[-1]); assert d['status']=='active'"
assert_fails bash "$WS/scripts/start-plan.sh" "$P2"

# --- 3. add-plan-doc via wrapper and direct as.py -----------------------------
OUT="$(bash "$WS/scripts/add-plan-doc.sh" "$P2" design)"
assert_output_contains "$OUT" "design.md added"
assert_fails bash "$WS/scripts/add-plan-doc.sh" "$P2" design
OUT="$(python3 "$AS" add-plan-doc "$P1" research)"
assert_output_contains "$OUT" "research.md added"
assert_fails python3 "$AS" add-plan-doc "$P2" bogus-doc

# --- 4. --no-commit opt-out on wrapper ----------------------------------------
make_plan_ready "$WS" "as no commit" dev
P3="$READY_PLAN_ID"
OUT="$(bash "$WS/scripts/start-plan.sh" "$P3" --no-commit)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
[ -n "$(git -C "$WS" status --porcelain)" ] || fail "--no-commit left clean ledger"
git -C "$WS" add -A && git -C "$WS" commit -qm "test: commit pending plan"

# --- 5. register-module create / adopt via wrapper and direct as.py -----------
OUT="$(bash "$WS/scripts/register-module.sh" alpha-mod "alpha purpose")"
assert_output_contains "$OUT" "ledger committed:"
assert_contains "$WS/register.md" "alpha-mod"

mkdir -p "$WS/adopt-dir"
printf 'pre-existing content\n' > "$WS/adopt-dir/keep.txt"
OUT="$(python3 "$AS" register-module --adopt adopt-dir "adopted tool")"
assert_output_contains "$OUT" "ledger committed: "
# adopt commits register.md only — pre-existing untracked dir stays uncommitted
git -C "$WS" log -1 --format= --name-only | grep -qx 'adopt-dir/keep.txt' \
  && fail "adopt auto-commit swept adopted content" || true
git -C "$WS" status --porcelain -- adopt-dir/ | grep -q 'adopt-dir' || fail "adopted dir unexpectedly committed"

# --- 6. revise-iteration via wrapper and direct as.py -------------------------
P_ACTIVE="$(python3 "$AS" list-plans --json | python3 -c "import json,sys; ps=[p for p in json.load(sys.stdin)['plans'] if p['status']=='active']; print(ps[0]['id'])")"
OUT="$(bash "$WS/scripts/new-iteration.sh" "$P_ACTIVE" "revise target")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
python3 - "$WS/iterations/iteration_$IID/readme.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p).read().replace("<!-- metrics / conclusion; required before closing the iteration -->", "ok result")
open(p, "w").write(s)
EOF
bash "$WS/scripts/close-iteration.sh" "$IID" "initial result" >/dev/null
OUT="$(bash "$WS/scripts/revise-iteration.sh" "$IID" --summary "revised summary" --result "revised result" --evidence "t65:a")"
assert_output_contains "$OUT" "revised iteration_"
OUT2="$(python3 "$AS" revise-iteration "$IID" --summary "revised summary" --result "revised result" --evidence "t65:a")"
assert_output_contains "$OUT2" "nothing"
OUT3="$(python3 "$AS" revise-iteration "$IID" --result "another result" --evidence "t65:b" --dry-run)"
assert_output_contains "$OUT3" "DRY-RUN"

# --- 7. interlock with bash lib.sh as_lock (bash holds, Python waits) ---------
(
  . "$WS/scripts/lib.sh"
  as_lock
  echo bash-held > "$AS_TMPDIR/held"
  sleep 1.5
)
# Interlock probe on a fresh document (report or design on free plan)
make_plan_ready "$WS" "lock probe plan" dev
LP="$READY_PLAN_ID"
bash "$WS/scripts/start-plan.sh" "$LP" >/dev/null
( . "$WS/scripts/lib.sh"; as_lock; sleep 1.5 ) &
HOLDER_PID=$!
sleep 0.3
T0=$(python3 -c 'import time; print(time.time())')
OUT="$(python3 "$AS" add-plan-doc "$LP" design)"
T1=$(python3 -c 'import time; print(time.time())')
wait "$HOLDER_PID"
python3 - "$T0" "$T1" <<'EOF'
import sys
t0, t1 = float(sys.argv[1]), float(sys.argv[2])
assert t1 - t0 >= 0.9, f"as.py did not wait for bash as_lock (waited {t1-t0:.2f}s)"
EOF
[ ! -e "$WS/.scripts.lock" ] || fail ".scripts.lock left behind after lock interop"
assert_fails test -e "$WS/.scripts.lock"
[ -z "$(find "$WS" -name ".as-tmp.*" -print -quit)" ] || fail "temp atomic files left behind"
python3 "$AS" list-plans --json | python3 -c "import json,sys; assert any(x['id']==sys.argv[1] for x in json.load(sys.stdin)['plans'])" "$LP"

rm -rf "$SB"
echo "PASS t65"
