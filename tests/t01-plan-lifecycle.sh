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
assert_contains "$WS/plan.md" "| $ID | dev-plan | test plan alpha | active |"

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
[ -d "$WS/plan/done/$(basename "$PKG")" ] || fail "plan package not moved to plan/done/"
[ ! -e "$PKG" ] || fail "plan package still in plan/todo/"
assert_contains "$WS/plan/done/$(basename "$PKG")/progress.md" "status: done"
[ "$(python3 "$WS/scripts/plan-check.py" hash "$WS/plan/done/$(basename "$PKG")/plan.md")" = "$HASH" ] || fail "completion changed plan.md"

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
  f && /^\| [0-9]/ { n++ }
  END { print n+0 }
' "$WS/plan.md")"
[ "$DONE_ROWS" -le 10 ] || fail "Done table has $DONE_ROWS rows (> 10)"
assert_contains "$WS/plan.md" "| $LAST |"

git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: v2 plan lifecycle" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"

# Orphan Todo rows still reserve ids and must not be reused.
python3 - "$WS/plan.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text().rstrip() + "\n| 9999 | dev-plan | Ghost Plan | todo | 2026-08-05 | [plan/todo/9999-ghost/plan.md](plan/todo/9999-ghost/plan.md) |\n"
p.write_text(s)
PY
OUT="$(bash "$WS/scripts/new-plan.sh" "after orphan")"
assert_output_contains "$OUT" "plan:10000"
python3 - "$WS/plan.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text("\n".join(l for l in p.read_text().split("\n") if "| 9999 |" not in l) + "\n")
PY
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
