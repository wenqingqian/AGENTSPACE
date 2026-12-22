#!/usr/bin/env bash
# t54: notes lifecycle — notes-migrate defaults missing Status to unverified
# (never auto-trusted), verify-note promotes after checking, refresh-note-index
# rebuilds notes.md from effective-active notes and keeps Takeaway mirrored to
# Current; migrations/index rebuild are idempotent and doctor hints report-only.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t54)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "notes lifecycle plan" dev
PID="$READY_PLAN_ID"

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
assert_contains "$WS/notes/check.md" "> Status: unverified"
assert_contains "$WS/notes/check.md" "> Current: The old takeaway."
OUT="$(cd "$WS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "nothing"

# unverified note is kept out of default notes.md until explicitly verified
OUT="$(cd "$WS" && bash scripts/refresh-note-index.sh)"
assert_contains "$WS/notes/check.md" "UNVERIFIED"
assert_not_contains "$WS/notes.md" "notes/check.md"
assert_ok python3 "$WS/scripts/as.py" verify-note notes/check.md --topic check-topic
assert_contains "$WS/notes/check.md" "> Status: active"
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

# Plan lifecycle hint: a ready todo package remains report-only.
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "t54 fixture" >/dev/null
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)" || fail "doctor must stay green on report-only hints"
assert_output_contains "$OUT" "plan:$PID is ready"
assert_output_contains "$OUT" "Workspace consistent"

rm -rf "$SB"
echo "PASS t54"
