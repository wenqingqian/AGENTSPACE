#!/usr/bin/env bash
# t53: a hand-created module directory must not bypass the light edition guard.
# The official expand-light copy (full module set present) is accepted so the
# update flow can run before its AGENTS.md sync; a single handoff/tests dir is
# not.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d /tmp/as-test-t53-XXXXXX)" || fail "mktemp"
PROJ="$SB/project"
mkdir -p "$PROJ"
( cd "$PROJ" && bash "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" >/dev/null 2>&1 ) \
  || fail "light init failed"
WS="$PROJ/AGENTSPACE"

mkdir -p "$WS/handoff"
assert_fails bash "$WS/scripts/handoff.sh" --list
OUT="$(bash "$WS/scripts/handoff.sh" --list 2>&1 || true)"
assert_output_contains "$OUT" "light workspace"
assert_fails bash "$WS/scripts/new-iteration.sh" 1 "x"

FULL="$(build_sandbox t53full)"
assert_ok bash "$FULL/AGENTSPACE/scripts/handoff.sh" --list

rm -rf "$SB" "$FULL"
echo "PASS t53"
