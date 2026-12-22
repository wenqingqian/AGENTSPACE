#!/usr/bin/env bash
# t33: exp-plan v2 lifecycle — one experiment goal is one plan package with
# hypotheses, rounds, tracked configs, local runs, a tracked report and the
# same start/complete contract as dev-plan.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t33)"
WS="$SB/AGENTSPACE"

make_plan_ready "$WS" "latency experiment" exp
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
[ -f "$PKG/report.md" ] || fail "exp-plan must start with report.md"
[ -d "$PKG/content/config" ] && [ -d "$PKG/content/runs" ] || fail "exp-plan content categories missing"
[ ! -e "$WS/exp.md" ] && [ ! -d "$WS/exp" ] || fail "standalone exp module must not exist"

# Missing report blocks activation; restore from the shipped template.
rm "$PKG/report.md"
assert_fails bash "$WS/scripts/start-plan.sh" "$ID"
sed "s/{{ID}}/$ID/g" "$WS/templates/plan-report-exp.md" > "$PKG/report.md"

printf 'iters: 200\n' > "$PKG/content/config/run1.yaml"
mkdir -p "$PKG/content/runs/run1"
printf 'round 1 log\n' > "$PKG/content/runs/run1/run.log"
python3 - "$PKG/content_index.md" <<'EOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
s = s.rstrip() + "\n| content/config/run1.yaml | Baseline configuration | user | agent | tracked | active |\n| content/runs/run1/ | Round 1 raw output | generated | script | local | generated |\n"
p.write_text(s)
EOF

OUT="$(bash "$WS/scripts/start-plan.sh" "$ID" 2>&1)" || fail "exp-plan start failed: $OUT"
assert_output_contains "$OUT" "plan:$ID active"

python3 - "$PKG" <<'EOF'
from pathlib import Path
import sys
pkg = Path(sys.argv[1])
progress = pkg / "progress.md"
s = progress.read_text()
s = s.replace("| R1 | Baseline versus treatment | content/config/run1.yaml | pending | - |",
              "| R1 | Baseline versus treatment | content/config/run1.yaml | 42ms -> 31ms | content/runs/run1/ |")
s = s.replace("| AC-1 | report and content index | pending | - |",
              "| AC-1 | report and content index | pass | report.md and content_index.md |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Treatment improved the target metric under the fixed protocol.")
progress.write_text(s)
report = pkg / "report.md"
pid = (pkg / "plan.md").read_text().split("id: ", 1)[1].splitlines()[0].strip()
report.write_text(f"""---
schema: agentspace.report/v2
plan: {pid}
---

# Report

## Conclusion

The treatment improved the metric under the fixed protocol.

## Hypothesis verdict

H1 is supported.

## Results vs decision rules

The observed result met the predeclared success threshold.

## Acceptance evidence

AC-1 is satisfied by the tracked report and indexed config/run bundle.

## Verification

The bounded round completed and the recorded evidence is reproducible.

## Limitations and follow-ups

- Single environment and bounded sample.
""")
EOF

OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "experiment goal answered")" || fail "exp-plan completion failed: $OUT"
assert_output_contains "$OUT" "plan:$ID done"
[ -f "$WS/plan/done/$(basename "$PKG")/report.md" ] || fail "report moved to done package"
[ ! -e "$PKG" ] || fail "exp-plan remains in todo"

git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: exp-plan lifecycle" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"
# content/runs is local-only and must remain untracked by git.
[ -f "$WS/plan/done/$(basename "$PKG")/content/runs/run1/run.log" ] || fail "local run artifact removed"
if git -C "$WS" ls-files | grep -Fq "content/runs/run1/run.log"; then
  fail "local run artifact entered git"
fi

rm -rf "$SB"
echo "PASS t33"
