#!/usr/bin/env bash
# t40: v2 completion gates — arbitrary root docs are rejected, optional docs
# must follow their template and be filled before completion, and a dev-plan
# closes only after tasks, verification and outcome are complete.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t40)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "completion gate plan" dev
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$ID" >/dev/null

# Arbitrary root Markdown is rejected.
printf '# notes\n' > "$PKG/notes.md"
OUT="$(python3 "$WS/scripts/plan-check.py" validate "$WS" "$PKG" 2>&1 || true)"
assert_output_contains "$OUT" "unexpected root entry: notes.md"
rm "$PKG/notes.md"

# An optional report is created only through the allow-listed helper and must
# be completed before the plan closes.
bash "$WS/scripts/add-plan-doc.sh" "$ID" report >/dev/null
python3 - "$PKG/progress.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | test output |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- completion evidence recorded")
p.write_text(s)
EOF
OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "must fail on empty report" 2>&1 || true)"
assert_output_contains "$OUT" "report.md: section 'Conclusion' has no content"

python3 - "$PKG/report.md" "$PKG/plan.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
pid = Path(sys.argv[2]).read_text().split("id: ", 1)[1].splitlines()[0].strip()
p.write_text(f"""---
schema: agentspace.report/v2
plan: {pid}
---

# Report

## Conclusion

The plan completed with documented evidence.

## What changed

The bounded development change was implemented.

## Acceptance evidence

AC-1 is satisfied by the recorded test output.

## Verification

The repository check passed.

## Limitations and follow-ups

- None.
""")
EOF

git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "test: complete plan fixture" >/dev/null || true
OUT="$(bash "$WS/scripts/complete-plan.sh" "$ID" done "completion gates passed")" || fail "complete-plan failed: $OUT"
assert_output_contains "$OUT" "plan:$ID done"
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "test: plan closed" >/dev/null || true
assert_ok bash "$WS/scripts/doctor.sh"

rm -rf "$SB"
echo "PASS t40"
