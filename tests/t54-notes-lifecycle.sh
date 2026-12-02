#!/usr/bin/env bash
# t54: notes lifecycle — notes-migrate adds Status/Current, refresh-note-index
# mirrors Current into the notes.md Takeaway, both are idempotent, the dry-run
# writes nothing, and doctor's notes/plan-lifecycle hints are report-only.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t54)"
WS="$SB/AGENTSPACE"
( cd "$WS" && bash scripts/new-plan.sh "notes lifecycle plan" >/dev/null )
PID="$(ls "$WS"/plan/todo | head -1 | cut -d- -f1)"

cat > "$WS/notes/check.md" <<EOF
# Check note

> Created: 2026-12-02
> Tags: performance/io
> Source: plan:$PID

## Conclusion

The old takeaway.

## Details

Reproduce with the fixture.
EOF
printf '| Check note | performance/io | stale takeaway | plan:%s | 2026-12-02 | [notes/check.md](notes/check.md) |\n' "$PID" >> "$WS/notes.md"

OUT="$(cd "$WS" && bash scripts/notes-migrate.sh --dry-run)"
assert_output_contains "$OUT" "DRY-RUN"
assert_not_contains "$WS/notes/check.md" "> Status:"
OUT="$(cd "$WS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "CHANGED notes/check.md"
assert_contains "$WS/notes/check.md" "> Status: active"
assert_contains "$WS/notes/check.md" "> Current: The old takeaway."
OUT="$(cd "$WS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "nothing"

OUT="$(cd "$WS" && bash scripts/refresh-note-index.sh)"
assert_output_contains "$OUT" "CHANGED notes.md"
assert_contains "$WS/notes.md" "The old takeaway."
OUT="$(cd "$WS" && bash scripts/refresh-note-index.sh)"
assert_output_contains "$OUT" "nothing"

# A direct Current edit is mirrored on the next refresh; doctor reports no
# notes consistency finding afterwards.
python3 - "$WS/notes/check.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("> Current: The old takeaway.", "> Current: The corrected takeaway.")
open(p, "w", encoding="utf-8").write(s)
EOF
( cd "$WS" && bash scripts/refresh-note-index.sh >/dev/null )
assert_contains "$WS/notes.md" "The corrected takeaway."
NOTES_CHECK="$(python3 "$WS/scripts/doctor-content.py" "$WS" notes)"
printf '%s' "$NOTES_CHECK" | grep -Fq "differs from Current" && fail "doctor-content notes still reports a stale takeaway"
printf '%s' "$NOTES_CHECK" | grep -Fq "missing > Current:" && fail "doctor-content notes still reports a missing Current"

# Plan lifecycle hint: all milestones checked but the plan is still todo.
PTODO="$(ls "$WS"/plan/todo/"$PID"-*.md)"
python3 - "$PTODO" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("- [ ] ", "- [x] ", 1)
open(p, "w", encoding="utf-8").write(s)
EOF
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "t54 fixture" >/dev/null
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)" || fail "doctor must stay green on report-only hints"
assert_output_contains "$OUT" "all milestones are checked"
assert_output_contains "$OUT" "Workspace consistent"

rm -rf "$SB"
echo "PASS t54"
