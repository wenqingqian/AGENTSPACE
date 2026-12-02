#!/usr/bin/env bash
# t55: the v1.8.1 migration verbs run through update-assets inside the
# transaction lock (AS_LOCK_EXTERNAL), change the expected files, and report
# them in the CHANGED manifest.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t55)"
WS="$SB/AGENTSPACE"
UPD="$REPO/skills/agentspace-update/scripts/update-assets.sh"

( cd "$WS" && bash scripts/new-plan.sh "migration verb plan" >/dev/null )
PID="$(ls "$WS"/plan/todo | head -1 | cut -d- -f1)"
PDOC="$(basename "$(ls "$WS"/plan/todo/"$PID"-*.md)")"
cat > "$WS/notes/old.md" <<EOF
# Old note

> Created: 2026-12-02
> Tags: performance/io
> Source: plan:$PID

## Conclusion

Migration verb conclusion.

## Details
EOF
printf '| Old note | performance/io | stale | plan:%s | 2026-12-02 | [notes/old.md](notes/old.md) |\n' "$PID" >> "$WS/notes.md"

# Pre-v1.8.1 shapes: root-relative plan link + the row under Base plans.
python3 - "$WS/plan/index.md" "$PID" "$PDOC" <<'EOF'
import sys
p, pid, doc = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(p, encoding="utf-8").readlines()
row_index = next(i for i, line in enumerate(lines) if line.startswith("| " + pid + " |"))
row = lines.pop(row_index)
row = row.replace("](todo/" + doc + ")", "](plan/todo/" + doc + ")")
start = lines.index("## Base plans\n")
sep = next(i for i in range(start, len(lines)) if lines[i].startswith("| ---"))
lines.insert(sep + 1, row)
open(p, "w", encoding="utf-8").writelines(lines)
EOF

git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "t55 fixture" >/dev/null
git -C "$WS" tag pre-update-v1.8.0

OUT="$(bash "$UPD" "$SB" normalize-index)"
assert_output_contains "$OUT" "CHANGED plan/index.md"
assert_contains "$WS/plan/index.md" "](todo/$PDOC)"
python3 - "$WS/plan/index.md" "$PID" <<'EOF'
import sys
p, pid = sys.argv[1], sys.argv[2]
lines = open(p, encoding="utf-8").readlines()
row = next(i for i, line in enumerate(lines) if line.startswith("| " + pid + " |"))
base = lines.index("## Base plans\n")
if row > base:
    raise SystemExit("plan row still under Base plans")
EOF

OUT="$(bash "$UPD" "$SB" notes-migrate)"
assert_output_contains "$OUT" "CHANGED notes/old.md"
assert_contains "$WS/notes/old.md" "> Status: active"
assert_contains "$WS/notes/old.md" "> Current: Migration verb conclusion."

OUT="$(bash "$UPD" "$SB" refresh-note-index)"
assert_output_contains "$OUT" "CHANGED notes.md"
assert_contains "$WS/notes.md" "Migration verb conclusion."

# Idempotent at the verb level.
OUT="$(bash "$UPD" "$SB" normalize-index)"
assert_output_contains "$OUT" "nothing"
OUT="$(bash "$UPD" "$SB" notes-migrate)"
assert_output_contains "$OUT" "nothing"
OUT="$(bash "$UPD" "$SB" refresh-note-index)"
assert_output_contains "$OUT" "nothing"

rm -rf "$SB"
echo "PASS t55"
