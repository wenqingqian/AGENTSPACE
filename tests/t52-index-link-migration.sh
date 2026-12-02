#!/usr/bin/env bash
# t52: index links are relative to the index file that carries them, the
# fix-index-links dry-run/migration is idempotent, and fix-plan-index moves a
# misplaced numeric plan row out of the Base plans table back into the main
# Plans table.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t52)"
WS="$SB/AGENTSPACE"

( cd "$WS" && bash scripts/new-plan.sh "link test plan" >/dev/null )
PID="$(ls "$WS"/plan/todo | head -1 | cut -d- -f1)"
PDOC="$(basename "$(ls "$WS"/plan/todo/"$PID"-*.md)")"
# plan.md is an entry view at the root; plan/index.md lives in plan/.
assert_contains "$WS/plan.md" "plan/todo/$PDOC"
assert_contains "$WS/plan/index.md" "](todo/$PDOC)"

( cd "$WS" && bash scripts/new-iteration.sh "$PID" "link test iteration" >/dev/null )
IID="$(ls "$WS"/iterations | grep -E '^iteration_[0-9]+$' | head -1 | sed 's/iteration_//')"
assert_contains "$WS/iterations.md" "iterations/iteration_$IID/readme.md"
assert_contains "$WS/iterations/index.md" "](iteration_$IID/readme.md)"

( cd "$WS" && bash scripts/new-exp.sh "link test exp" --plan "$PID" >/dev/null )
XID="$(ls "$WS"/exp/todo | head -1 | sed 's/^exp_//; s/-.*//')"
assert_contains "$WS/exp.md" "exp/todo/exp_$XID-"
assert_contains "$WS/exp/index.md" "](todo/exp_$XID-"

# A legacy root-relative link is migrated to the index-relative form; the
# second run is a no-op.
python3 - "$WS/plan/index.md" "$PDOC" <<'EOF'
import sys
p, doc = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()
s = s.replace("](todo/" + doc + ")", "](plan/todo/" + doc + ")")
open(p, "w", encoding="utf-8").write(s)
EOF
OUT="$(cd "$WS" && bash scripts/fix-index-links.sh)"
assert_output_contains "$OUT" "CHANGED plan/index.md"
assert_contains "$WS/plan/index.md" "](todo/$PDOC)"
OUT="$(cd "$WS" && bash scripts/fix-index-links.sh)"
assert_output_contains "$OUT" "nothing"

# Move the plan row under "## Base plans" (the pre-v1.8.1 new-plan shape), then
# migrate it back into the main table.
python3 - "$WS/plan/index.md" "$PID" <<'EOF'
import sys
p, pid = sys.argv[1], sys.argv[2]
lines = open(p, encoding="utf-8").readlines()
row = [line for line in lines if line.startswith("| " + pid + " |")][0]
lines.remove(row)
start = lines.index("## Base plans\n")
sep = next(i for i in range(start, len(lines)) if lines[i].startswith("| ---"))
lines.insert(sep + 1, row)
open(p, "w", encoding="utf-8").writelines(lines)
EOF
OUT="$(cd "$WS" && bash scripts/fix-plan-index.sh)"
assert_output_contains "$OUT" "CHANGED plan/index.md"
python3 - "$WS/plan/index.md" "$PID" <<'EOF'
import sys
p, pid = sys.argv[1], sys.argv[2]
lines = open(p, encoding="utf-8").readlines()
row = next(i for i, line in enumerate(lines) if line.startswith("| " + pid + " |"))
base = lines.index("## Base plans\n")
if row > base:
    raise SystemExit("plan row still under Base plans")
EOF
OUT="$(cd "$WS" && bash scripts/fix-plan-index.sh)"
assert_output_contains "$OUT" "nothing"

echo "PASS t52"
