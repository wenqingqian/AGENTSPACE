#!/usr/bin/env bash
# t66: runs.jsonl structured run ledger — git-tracked append-only records per
# plan, local-only content/runs artifacts hashed by sha256, Rounds view
# generated from runs.jsonl, record validation, compare-runs and check-decision
# queries, concurrent record atomicity, and no Rounds injection on dev-plan.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t66)"
WS="$SB/AGENTSPACE"
AS="$WS/scripts/as.py"

make_plan_ready "$WS" "runs ledger exp" exp
PID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
[ -f "$PKG/runs.jsonl" ] || fail "new-plan.sh did not create empty runs.jsonl"
bash "$WS/scripts/start-plan.sh" "$PID" >/dev/null

# artifact in local-only content/runs (gitignored)
mkdir -p "$PKG/content/runs/r1"
printf 'raw output bytes\n' > "$PKG/content/runs/r1/out.log"
python3 - "$PKG/content_index.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
marker = "| Path | Purpose | Source | Writer | Git | Status |"
sep = "| --- | --- | --- | --- | --- | --- |"
assert sep in s
s = s.replace(sep, sep + "\n| content/runs/r1/ | Run r1 raw outputs | test run | agent | local | active |", 1)
p.write_text(s)
EOF

# record R1 baseline loss=10 seed=1, then dirty unrelated env.md before next record
OUT="$(python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":10}' --primary-metric loss --seed 1 --config baseline-config-a --note "baseline run" --artifact "content/runs/r1/out.log")"
assert_output_contains "$OUT" "R1 recorded"
grep -q '"status":"keep"\|"status": "keep"' "$PKG/runs.jsonl" || fail "runs.jsonl first line not JSON record"
git -C "$WS" check-ignore -q "$PKG/content/runs/r1/out.log" || fail "content/runs raw artifact not ignored"
git -C "$WS" check-ignore -q "$PKG/runs.jsonl" && fail "runs.jsonl must be git-tracked, not ignored" || true

printf '\n<!-- unrelated agent env edit -->\n' >> "$WS/env.md"
python3 - "$PKG/runs.jsonl" <<'EOF'
import hashlib, json, sys
lines = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
assert len(lines) == 1, lines
r = lines[0]
assert r["run_id"] == "R1" and r["metrics"]["loss"] == 10
assert r["artifacts"][0]["sha256"] == hashlib.sha256(b"raw output bytes\n").hexdigest()
EOF

python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":4}' --primary-metric loss --seed 11 --note "candidate seed 11 improved" >/dev/null
OUT="$(python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":6}' --primary-metric loss --seed 22 --note "candidate seed 22 improved" --no-commit)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
# env.md unrelated edit was NOT committed by earlier record-run auto-commits
git -C "$WS" status --porcelain -- env.md | grep -q 'env.md' || fail "record-run swept unrelated env.md edit"
[ -n "$(git -C "$WS" status --porcelain -- "${PKG#$WS/}/runs.jsonl")" ] || fail "--no-commit run was committed"
git -C "$WS" add -A && git -C "$WS" commit -qm "test: sync ledger"

assert_contains "$PKG/progress.md" "| R1 |"
assert_contains "$PKG/progress.md" "| R3 |"
OUT_VAL="$(python3 "$WS/scripts/plan-check.py" validate "$WS" "$PKG" --phase ready 2>&1)" || { echo "$OUT_VAL"; fail "generated Rounds failed ready validation"; }

# Rounds evidence contains no local-only content/ paths (portable across clones)
python3 - "$PKG/progress.md" <<'EOF'
import sys
s = open(sys.argv[1]).read()
sec = s.split("## Rounds\n", 1)[1].split("\n## ", 1)[0]
for line in sec.splitlines():
    if line.startswith("| R"):
        assert "content/runs/" not in line, line
EOF

# invalid records never append partial lines
BEFORE_N="$(grep -c . "$PKG/runs.jsonl")"
assert_fails python3 "$AS" record-run "$PID" --status bogus --metrics '{"loss":1}' --primary-metric loss --note x
assert_fails python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":NaN}' --primary-metric loss --note x
assert_fails python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":1}' --primary-metric other --note x
assert_fails python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":1}' --primary-metric loss --note x --run-id R1
assert_fails python3 "$AS" record-run "$PID" --status keep --metrics '{"loss":1}' --primary-metric loss --note x --artifact no/such/file
[ "$(grep -c . "$PKG/runs.jsonl")" = "$BEFORE_N" ] || fail "invalid record-run appended to runs.jsonl"

# compare-runs lower loss better
C_OUT="$(python3 "$AS" compare-runs "$PID" --metric loss --direction lower --json)"
python3 - "$C_OUT" <<'EOF'
import json, sys
d = json.loads(sys.argv[1])
assert d["best_value"] == 4 and "R2" in d["best_run_ids"], d
assert d["count"] == 3
EOF

# check-decision adopt / inconclusive / reject
D_ADOPT="$(python3 "$AS" check-decision "$PID" --baseline R1 --metric loss --direction lower --min-seeds 2 --json)"
python3 - "$D_ADOPT" <<'EOF'
import json, sys
d = json.loads(sys.argv[1])
assert d["verdict"] == "adopt", d
EOF
D_INCON="$(python3 "$AS" check-decision "$PID" --baseline R1 --metric loss --direction lower --min-seeds 5 --json)"
python3 - "$D_INCON" <<'EOF'
import json, sys
assert json.loads(sys.argv[1])["verdict"] == "inconclusive"
EOF

# concurrent 6 records -> 6 unique run_ids and clean Rounds table
PIDS=()
for k in 1 2 3 4 5 6; do
  python3 "$AS" record-run "$PID" --status keep --metrics "{\"loss\":$((20+k))}" --primary-metric loss --note "parallel probe $k" --no-commit >/dev/null &
  PIDS+=($!)
done
for p in "${PIDS[@]}"; do wait "$p" || fail "concurrent record-run failed"; done
python3 - "$PKG/runs.jsonl" <<'EOF'
import json, re, sys
runs = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
ids = [r["run_id"] for r in runs]
assert len(ids) == len(set(ids)), ids
EOF
python3 "$AS" render-rounds "$PID" >/dev/null
assert_ok python3 "$WS/scripts/plan-check.py" validate "$WS" "$PKG" --phase ready

# dev-plan has no Rounds section and record-run must not add one
make_plan_ready "$WS" "dev plan runs" dev
DP="$READY_PLAN_ID"
DPKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$DP" >/dev/null
python3 "$AS" record-run "$DP" --status discard --metrics '{"acc":0.5}' --primary-metric acc --note "worse dev config" >/dev/null
assert_not_contains "$DPKG/progress.md" "## Rounds"
assert_ok python3 "$WS/scripts/plan-check.py" validate "$WS" "$DPKG" --phase ready

# corrupt runs.jsonl rejected by plan-check validation
printf 'not-json-line\n' >> "$DPKG/runs.jsonl"
assert_fails python3 "$WS/scripts/plan-check.py" validate "$WS" "$DPKG" --phase ready

rm -rf "$SB"
echo "PASS t66"
