#!/usr/bin/env bash
# t38: core primitives kept after parallel-workspace removal — (1) new-plan
# --claim NNNN reserves a specific id atomically (todo/done/index rows block
# reuse, plain counter skips claimed ids, non-numeric claim refuses); (2)
# commit-check gates a linked worktree of a registered repo through its main
# checkout registration, while a worktree of an unregistered repo refuses.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t38)"
WS="$SB/AGENTSPACE"
HOST="$SB"
CID="$(printf '%04d' 7)"

OUT="$(bash "$WS/scripts/new-plan.sh" "claim target" --claim 7)"
assert_output_contains "$OUT" "plan:$CID"
assert_output_contains "$OUT" "(claimed)"
grep -q "^| $CID |" "$WS/plan/index.md" || fail "claimed id missing from plan/index.md"

OUT2="$(bash "$WS/scripts/new-plan.sh" "claim clash" --claim 7 2>&1 || true)"
assert_output_contains "$OUT2" "plan:$CID already exists"
NEXT="$(printf '%04d' 8)"
OUT="$(bash "$WS/scripts/new-plan.sh" "plain next")"
assert_output_contains "$OUT" "plan:$NEXT"

PKG="$(find "$WS/plan/todo" -mindepth 1 -maxdepth 1 -type d -name "$CID-*" -print -quit)"
fill_plan_package "$PKG" "$CID" "claim target" dev-plan
bash "$WS/scripts/start-plan.sh" "$CID" >/dev/null
python3 - "$PKG/progress.md" <<'PYEOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | done probe |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- done probe")
p.write_text(s)
PYEOF
bash "$WS/scripts/complete-plan.sh" "$CID" done "done probe" >/dev/null
OUT2="$(bash "$WS/scripts/new-plan.sh" "claim done clash" --claim 7 2>&1 || true)"
assert_output_contains "$OUT2" "plan:$CID already exists"

DONE_PKG="$(find "$WS/plan/done" -mindepth 1 -maxdepth 1 -type d -name "$CID-*" -print -quit)"
mv "$DONE_PKG" "$SB/removed-claim-package"
OUT2="$(bash "$WS/scripts/new-plan.sh" "claim index clash" --claim 7 2>&1 || true)"
assert_output_contains "$OUT2" "plan:$CID already exists"
OUT2="$(bash "$WS/scripts/new-plan.sh" "claim bad" --claim abc 2>&1 || true)"
assert_output_contains "$OUT2" "Id must be numeric"

bash "$WS/scripts/repos.sh" --add "$HOST" >/dev/null
printf '/worktrees/\n' >> "$HOST/.gitignore"
WTP="$HOST/worktrees/lane-gate"
git -C "$HOST" add .gitignore
git -C "$HOST" -c user.name=test -c user.email=test@test commit -qm "ignore worktrees"
git -C "$HOST" worktree add "$WTP" -b lane-gate >/dev/null 2>&1 || fail "worktree add failed"

CC="$WS/scripts/commit-check.sh"
printf 'token line for the gate\n' > "$WTP/token.txt"
git -C "$WTP" add token.txt
CODE=0; OUT="$(bash "$CC" "$WTP" "self check token" 2>&1)" || CODE=$?
[ "$CODE" -eq 0 ] || fail "commit-check refused a registered repo's linked worktree (exit $CODE): $OUT"
assert_output_contains "$OUT" "gated as the same repo"

mkdir -p "$SB/other" && git -C "$SB/other" init -q -b main
printf 'x\n' > "$SB/other/a.txt" && git -C "$SB/other" add a.txt
git -C "$SB/other" -c user.name=test -c user.email=test@test commit -qm init >/dev/null
git -C "$SB/other" worktree add "$SB/other-wt" -b side >/dev/null 2>&1
printf 'token\n' > "$SB/other-wt/token.txt" && git -C "$SB/other-wt" add token.txt
CODE=0; OUT="$(bash "$CC" "$SB/other-wt" "self check token" 2>&1)" || CODE=$?
[ "$CODE" -eq 2 ] || fail "unregistered repo's worktree must exit 2 (got $CODE): $OUT"

rm -rf "$SB"
echo "PASS: t38"
