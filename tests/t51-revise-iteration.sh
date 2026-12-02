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

# Idempotent: the same values and correction line add nothing.
OUT="$(cd "$WS" && bash scripts/revise-iteration.sh "$IID" --summary "revised title" --result "revised result" --evidence "test:t51")"
assert_output_contains "$OUT" "nothing"

# --dry-run reports the planned change but does not write.
OUT="$(cd "$WS" && bash scripts/revise-iteration.sh "$IID" --summary "dry title" --evidence "test:t51-dry" --dry-run)"
assert_output_contains "$OUT" "DRY-RUN"
assert_not_contains "$WS/iterations/index.md" "dry title"
assert_not_contains "$README" "test:t51-dry"

echo "PASS t51"
