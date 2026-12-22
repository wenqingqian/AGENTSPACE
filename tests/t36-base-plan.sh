#!/usr/bin/env bash
# t36: v2 plan contract integrity — start-plan pins plan.md, direct drift is
# report-only, revise-plan replaces exactly one declared section, records the
# user instruction/hashes, and updates the pinned hash.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t36)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "contract revision plan" dev
ID="$READY_PLAN_ID"
PKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$ID" >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "test: plan activated" >/dev/null
HASH0="$(python3 "$WS/scripts/plan-check.py" hash "$PKG/plan.md")"
assert_contains "$WS/plan/index.md" "$HASH0"
cp "$PKG/plan.md" "$SB/plan.before.md"

# Unapproved drift is reported, never repaired or auto-accepted.
printf '\nUnapproved contract drift.\n' >> "$PKG/plan.md"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "differs from its pinned contract hash"
assert_output_contains "$OUT" "do not auto-repair"
assert_fails bash "$WS/scripts/complete-plan.sh" "$ID" done "should fail"
cp "$SB/plan.before.md" "$PKG/plan.md"
assert_ok bash "$WS/scripts/doctor.sh"

# revise-plan replaces the named section only and records the instruction.
BEFORE_CONTEXT="$(sed -n '/^## Context$/,/^## /p' "$PKG/plan.md")"
printf '%s\n' 'Complete the bounded development task with documented evidence.' > "$SB/new-goal.md"
OUT="$(bash "$WS/scripts/revise-plan.sh" "$ID" --section Goal --instruction "Update Goal to require documented evidence." --content-file "$SB/new-goal.md")"
assert_output_contains "$OUT" "plan:$ID revised section 'Goal'"
assert_contains "$PKG/plan.md" "documented evidence"
assert_contains "$PKG/revisions.md" "### R1"
assert_contains "$PKG/revisions.md" "User instruction: Update Goal to require documented evidence."
assert_contains "$PKG/revisions.md" "Section: Goal"
[ "$(sed -n '/^## Context$/,/^## /p' "$PKG/plan.md")" = "$BEFORE_CONTEXT" ] || fail "revise-plan changed a non-target section"
HASH1="$(python3 "$WS/scripts/plan-check.py" hash "$PKG/plan.md")"
[ "$HASH1" != "$HASH0" ] || fail "plan hash did not change after revision"
assert_contains "$WS/plan/index.md" "$HASH1"

# A pre-existing unattributed drift blocks another scripted revision.
printf '\nmanual drift\n' >> "$PKG/plan.md"
OUT="$(bash "$WS/scripts/revise-plan.sh" "$ID" --section Goal --instruction "second edit" --content-file "$SB/new-goal.md" 2>&1 || true)"
assert_output_contains "$OUT" "already differs from the pinned hash"
rm -rf "$SB"
echo "PASS t36"
