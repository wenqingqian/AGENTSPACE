#!/usr/bin/env bash
# t01: v2 plan package lifecycle, contract pinning and Done-view truncation.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t01)"
WS="$SB/AGENTSPACE"

make_plan_ready "$WS" "test plan alpha" dev
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
[ -f "$PKG/plan.md" ] || fail "plan.md missing"
[ -f "$PKG/progress.md" ] || fail "progress.md missing"
[ -f "$PKG/content_index.md" ] || fail "content_index.md missing"
for c in config examples research reports runs; do [ -d "$PKG/content/$c" ] || fail "content/$c missing"; done

OUT="$(bash "$WS/scripts/start-plan.sh" "$ID")"
assert_output_contains "$OUT" "plan:$ID active"
HASH="$(python3 "$WS/scripts/plan-check.py" hash "$PKG/plan.md")"
assert_contains "$WS/plan/index.md" "$HASH"
assert_contains "$WS/plan.md" "[plan:$ID](plan/$(basename "$PKG")/plan.md)"
assert_contains "$WS/plan.md" "dev-plan · active — test plan alpha"

# Completion is blocked until the agent-maintained progress evidence is complete.
assert_fails bash "$WS/scripts/complete-plan.sh" "$ID" done "done"
python3 - "$PKG/progress.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | test output |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Test lifecycle completed.")
s = s.replace("- 2026-12-22 created", "- 2026-12-22 created\n- 2026-12-22 verified")
p.write_text(s)
PY
OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "test done")"
assert_output_contains "$OUT" "plan:$ID done"
[ -d "$PKG" ] || fail "plan package moved away from permanent flat path"
[ ! -e "$WS/plan/done" ] || fail "legacy plan/done directory created"
assert_contains "$PKG/progress.md" "status: done"
[ "$(python3 "$WS/scripts/plan-check.py" hash "$PKG/plan.md")" = "$HASH" ] || fail "completion changed plan.md"

# Done view keeps the newest 10 plans while every package remains on disk.
i=1
while [ "$i" -le 12 ]; do
  make_plan_ready "$WS" "trunc plan $i" dev
  TID="$READY_PLAN_ID"
  TP="$READY_PLAN_PKG"
  bash "$WS/scripts/start-plan.sh" "$TID" >/dev/null
  python3 - "$TP/progress.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | test output |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Truncation plan completed.")
p.write_text(s)
PY
  bash "$WS/scripts/complete-plan.sh" "$TID" done "trunc" >/dev/null
  LAST="$TID"
  i=$((i + 1))
done
DONE_ROWS="$(awk -v sec="## Done (last 10)" '
  $0 == sec { f=1; next }
  /^## / { f=0 }
  f && /^- \[plan:/ { n++ }
  END { print n+0 }
' "$WS/plan.md")"
[ "$DONE_ROWS" -le 10 ] || fail "Done list has $DONE_ROWS entries (> 10)"
assert_contains "$WS/plan.md" "[plan:$LAST]("

git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: v2 plan lifecycle" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"

# Orphan index.md rows reserve ids and must not be reused (index.md is source of truth).
python3 - "$WS" <<'EOF'
import sys
from pathlib import Path
sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
import plan_index
root = Path(sys.argv[1])
_, rows, order = plan_index.read_index(root)
rows["9999"] = {"ID": "9999", "Kind": "dev-plan", "Parent": "-", "Plan": "Ghost Plan", "Status": "todo",
               "Created": "2026-08-05", "Completed": "-", "Result": "-", "Contract": "-",
               "Link": "[9999-ghost/plan.md](9999-ghost/plan.md)"}
order.append("9999")
plan_index.write_index(root, rows, order)
EOF
OUT="$(bash "$WS/scripts/new-plan.sh" "after orphan")"
assert_output_contains "$OUT" "plan:10000"
OUT="$(bash "$WS/scripts/new-plan.sh" "after orphan 2")"
assert_output_contains "$OUT" "plan:10001"

OUT="$(bash "$WS/scripts/status.sh")"
assert_output_contains "$OUT" "## Project overview"
assert_output_contains "$OUT" "## Progress overview"
assert_output_contains "$OUT" "## In progress"
assert_output_contains "$OUT" "## Recent activity"
assert_output_contains "$OUT" "## Soft alerts ("
assert_output_contains "$OUT" "## Session entry"

make_plan_ready "$WS" "status probe plan" dev
PID="$READY_PLAN_ID"
bash "$WS/scripts/start-plan.sh" "$PID" >/dev/null
OUT="$(bash "$WS/scripts/new-iteration.sh" "$PID" "status probe")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
OUT="$(bash "$WS/scripts/status.sh")"
assert_output_contains "$OUT" "status probe (iteration_$IID)"

rm -rf "$SB"
echo "PASS t01"
