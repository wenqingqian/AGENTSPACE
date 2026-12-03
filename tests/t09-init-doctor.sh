#!/usr/bin/env bash
# t09: init does not run doctor automatically (v1.9.1) — doctor is explicit-only.
# Init points to the explicit command; no doctor header or summary appears. An
# explicit doctor run still exits green.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d "/tmp/as-test-t09-XXXXXX")" || exit 1
mkdir -p "$SB/project"
set +e
OUT="$(cd "$SB/project" && bash "$REPO/skills/agentspace-init/scripts/init-agentspace.sh" 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "init exited $rc"
assert_output_contains "$OUT" "Verification is explicit"
assert_output_not_contains "$OUT" "Self-check (doctor)"
assert_output_not_contains "$OUT" "init consistency"
assert_output_not_contains "$OUT" "snapshot: HEAD"
assert_output_not_contains "$OUT" "== Done:"

OUT2="$(bash "$SB/project/AGENTSPACE/scripts/doctor.sh" 2>&1)" || fail "explicit doctor run failed"
assert_output_contains "$OUT2" "== Done: 0 issues"
rm -rf "$SB"

echo "PASS t09"
