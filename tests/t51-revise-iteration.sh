#!/usr/bin/env bash
# t51: revise-iteration.sh updates the script-maintained Summary/Result cells
# (closed iteration), appends a correction line with evidence to the readme Log,
# is idempotent, and --dry-run writes nothing.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t51)"
WS="$SB/AGENTSPACE"

( cd "$WS" && bash scripts/new-plan.sh "revise test plan" >/dev/null )
PID="$(ls "$WS"/plan/todo | head -1 | cut -d- -f1)"
OUT="$(cd "$WS" && bash scripts/new-iteration.sh "$PID" "original title")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
README="$WS/iterations/iteration_$IID/readme.md"

python3 - "$README" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("<!-- metrics / conclusion; required before closing the iteration -->", "closed result: original")
open(p, "w", encoding="utf-8").write(s)
EOF
( cd "$WS" && bash scripts/close-iteration.sh "$IID" "original result" >/dev/null )

# The readme title is the source of truth; the entry Summary drifts after an edit.
python3 - "$README" "$IID" <<'EOF'
import sys
p, iid = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()
s = s.replace("# iteration_" + iid + " original title", "# iteration_" + iid + " revised title", 1)
open(p, "w", encoding="utf-8").write(s)
EOF

OUT="$(cd "$WS" && bash scripts/revise-iteration.sh "$IID" --summary "revised title" --result "revised result" --evidence "test:t51")"
assert_output_contains "$OUT" "revised iteration_$IID"
assert_contains "$WS/iterations/index.md" "revised title"
assert_contains "$WS/iterations/index.md" "revised result"
assert_contains "$WS/iterations.md" "revised title"
assert_contains "$WS/iterations.md" "revised result"
assert_contains "$README" "corrected:"
assert_contains "$README" "evidence: test:t51"

# Exact-cell regression (v1.8.2): the Plan column must survive and the summary/
# result must land in their own cells. The v1.8.1 script wrote one column left
# (awk -F'|' sees the leading empty field), overwriting Plan and shifting Result.
python3 - "$WS/iterations/index.md" "$WS/iterations.md" "$IID" "revised title" "revised result" <<'EOF'
import sys
idx, its, iid, summary, result = sys.argv[1:6]

def cells(path, ident):
    for line in open(path, encoding="utf-8"):
        if line.startswith("| " + ident + " |"):
            return [c.strip() for c in line.strip().strip("|").split("|")]
    raise SystemExit(f"row {ident} missing in {path}")

i = cells(idx, iid)
assert i[0] == iid, i
assert i[1].startswith("plan:"), f"Plan cell was overwritten: {i[1]!r}"
assert i[2] == summary, f"Summary cell: {i[2]!r}"
assert i[3] == "done", f"Status cell: {i[3]!r}"
assert i[6] == result, f"Result cell: {i[6]!r}"
r = cells(its, iid)
assert r[1].startswith("plan:"), f"iterations.md Plan cell was overwritten: {r[1]!r}"
assert r[2] == summary, f"iterations.md Summary: {r[2]!r}"
assert r[3] == result, f"iterations.md Result: {r[3]!r}"
print("cells OK")
EOF

# Idempotent: the same values and correction line add nothing.
OUT="$(cd "$WS" && bash scripts/revise-iteration.sh "$IID" --summary "revised title" --result "revised result" --evidence "test:t51")"
assert_output_contains "$OUT" "nothing"

# --dry-run reports the planned change but does not write.
OUT="$(cd "$WS" && bash scripts/revise-iteration.sh "$IID" --summary "dry title" --evidence "test:t51-dry" --dry-run)"
assert_output_contains "$OUT" "DRY-RUN"
assert_not_contains "$WS/iterations/index.md" "dry title"
assert_not_contains "$README" "test:t51-dry"

# A result on an in-progress iteration is refused (the v1.8.1 status check read
# the Summary cell, so the guard never fired).
OUT2="$(cd "$WS" && bash scripts/new-iteration.sh "$PID" "open title")"
IID2="$(printf '%s' "$OUT2" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
if ( cd "$WS" && bash scripts/revise-iteration.sh "$IID2" --result "should fail" --evidence "test:t51-open" >/dev/null 2>&1 ); then
  fail "revise-iteration accepted a result on an in-progress iteration"
fi
assert_not_contains "$WS/iterations/index.md" "should fail"
assert_not_contains "$WS/iterations.md" "should fail"

# Doctor must not flag the H1/Summary pair the script now maintains correctly.
DOCTOR_OUT="$(cd "$WS" && bash scripts/doctor.sh 2>&1 || true)"
assert_output_not_contains "$DOCTOR_OUT" "readme H1 and index Summary differ"

echo "PASS t51"
