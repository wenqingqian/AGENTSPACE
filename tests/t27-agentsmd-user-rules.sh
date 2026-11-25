#!/usr/bin/env bash
# t27: asset AGENTS.md v1.1.0 structure (User Rules split).
# The `## User Rules` section exists, comes after `## Discipline`, and is the LAST
# section; the Discipline section carries the two MUSTs added with it at the
# changelog-pinned position (after On script errors, before the unprefixed
# Content documents line); the milestone-trigger line carries the
# `user rule written` trigger; the user-rules section carries its placeholder
# comment (no realized entries in the asset).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

AG="$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md"
[ -f "$AG" ] || fail "asset AGENTS.md missing"

# section presence + ordering: Discipline < User Rules, and User Rules is the last section
grep -Fq "## Discipline" "$AG" || fail "Discipline section missing"
grep -Fq "## User Rules" "$AG" || fail "User Rules section missing"
n_disc="$(grep -nF "## Discipline" "$AG" | cut -d: -f1)"
n_user="$(grep -nF "## User Rules" "$AG" | cut -d: -f1)"
[ -n "$n_disc" ] && [ -n "$n_user" ] || fail "section headings unresolvable"
[ "$n_disc" -lt "$n_user" ] || fail "User Rules must come after Discipline"
LAST="$(grep -n '^## ' "$AG" | tail -1)"
assert_output_contains "$LAST" "User Rules"

# the two new MUSTs live INSIDE Discipline at the changelog-pinned position:
# On script errors < Guard the user rules < Code hygiene < Content documents < User Rules section
# (the hygiene MUST was renamed in place twice — 注释卫生 → 代码卫生 in v1.4.0,
#  then Code hygiene in the English rewrite — same position)
for s in "[MUST] Guard the user rules" "[MUST] Code hygiene" "[MUST] On script errors" "Content documents ("; do
  grep -Fq "$s" "$AG" || fail "expected '$s' in asset AGENTS.md"
done
n_anchor="$(grep -nF "[MUST] On script errors" "$AG" | cut -d: -f1)"
n_must1="$(grep -nF "[MUST] Guard the user rules" "$AG" | cut -d: -f1)"
n_must2="$(grep -nF "[MUST] Code hygiene" "$AG" | cut -d: -f1)"
n_content="$(grep -nF "Content documents (" "$AG" | cut -d: -f1)"
[ "$n_anchor" -lt "$n_must1" ] || fail "Guard the user rules must follow On script errors"
[ "$n_must1" -lt "$n_must2" ] || fail "Code hygiene must follow Guard the user rules"
[ "$n_must2" -lt "$n_content" ] || fail "Code hygiene must precede the Content documents line"
[ "$n_content" -lt "$n_user" ] || fail "Discipline MUSTs must precede the User Rules section"

# milestone trigger line gains user rule written before update applied
ML="$(grep -F -- '- **Milestone commits**' "$AG")"
[ -n "$ML" ] || fail "milestone trigger line missing"
assert_output_contains "$ML" "user rule written · update applied"

# user-rules section is the user-owned placeholder form (asset ships no entries)
grep -Fq "<!-- User rule entries are appended from here -->" "$AG" || fail "user-rules placeholder missing"
n_ph="$(grep -nF "<!-- User rule entries are appended from here -->" "$AG" | cut -d: -f1)"
[ "$n_ph" -gt "$n_user" ] || fail "placeholder must live inside the User Rules section"

echo "t27 PASS: asset AGENTS.md User Rules structure"
