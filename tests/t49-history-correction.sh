#!/usr/bin/env bash
# t49: historical-knowledge correction contract — the rule ships in both
# AGENTS.md editions and both daily-skill editions, the doctor reports a
# correction line without evidence as a hint only (exit code unchanged), and a
# well-formed correction stays quiet.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

FULL="$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md"
LIGHT="$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"
EN="$REPO/skills/agentspace/SKILL.md"
ZH="$REPO/skills/agentspace/SKILL.zh-CN.md"
DOC="$REPO/skills/agentspace-doctor/SKILL.md"

for f in "$FULL" "$LIGHT"; do
  assert_contains "$f" "Correct historical errors on discovery"
  assert_contains "$f" "evidence:"
  assert_contains "$f" "no closing gate"
done
assert_contains "$FULL" "Three tiers"
assert_contains "$FULL" "scripts/revise-iteration.sh"
assert_contains "$FULL" "plan goals/direction/acceptance and user-authored rules need the user's confirmation"
assert_contains "$LIGHT" "plan goals/direction/acceptance and user rules need the user's confirmation"
assert_contains "$EN" "Correct historical errors on discovery"
assert_contains "$EN" "scripts/revise-iteration.sh"
assert_contains "$ZH" "发现历史错误当场修正"
assert_contains "$ZH" "scripts/revise-iteration.sh"
assert_contains "$DOC" "Historical corrections (v1.8+)"

SB="$(build_sandbox t49)"
WS="$SB/AGENTSPACE"
DOCS="$WS/scripts/doctor.sh"

# a correction without evidence: hint only, exit code stays 0
PID="$(printf '%04d' 1)"
( cd "$WS" && bash scripts/new-plan.sh "correction fixture" >/dev/null )
printf '# note\n\n> Created: 2026-12-01\n> Source: plan:%s\n\n## Conclusion\n\n- 2026-12-01 corrected: stale claim (evidence: plan:%s)\n' "$PID" "$PID" > "$WS/notes/good.md"
printf '| correction note | x | y | plan:%s | 2026-12-01 | [notes/good.md](notes/good.md) |\n' "$PID" >> "$WS/notes.md"
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "t49 fixture" >/dev/null
assert_ok bash "$DOCS"
printf '\n- 2026-12-01 corrected: stale claim\n' >> "$WS/notes/good.md"
git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "t49 bad correction" >/dev/null
OUT="$(bash "$DOCS" 2>&1)" || fail "doctor must stay green on a correction hint"
assert_output_contains "$OUT" "correction line carries no (evidence:"
assert_output_contains "$OUT" "Workspace consistent"

rm -rf "$SB"
echo "PASS t49"
