#!/usr/bin/env bash
# t14: verify-release negative smoke — the release gate must ACTUALLY fail on
# broken inputs (gate-false-negative discipline, cf. notes/gate-false-negative).
# Sandbox = working-tree snapshot (.git + nested ledger excluded): the release
# gate runs BEFORE the release commit, so the negative smoke must exercise the
# tree that is about to be committed — the gate version under test is the
# working tree's. Baseline must pass; then each planted defect must fail with
# its check id: [11] rehearsal record dropped, [3] CHANGELOG ## Summary
# dropped, [12] realized bookkeeping id planted, [4] reverse constants pass,
# [14] ": " mapping indicator planted in a SKILL.md description, [13] gitignore
# region marker dropped / doubled / renamed away from the asset.
# Guards the gate itself, which t01-t13 never exercise.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d /tmp/as-test-t14-XXXXXX)" || fail "mktemp"
tar -C "$REPO" --exclude ./.git --exclude ./AGENTSPACE -cf - . | tar -xf - -C "$SB"
[ -f "$SB/verify-release.sh" ] || fail "working-tree snapshot not extractable"

# baseline: a clean snapshot must pass the gate
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[pass] release-ready"

# [12] scope positive control: local benchmark run output under
# benchmark/results/ is gitignored and out of scope for the realized-literal
# guard — the benchmark's agentspace-arm workspaces legitimately contain
# realized bookkeeping ids, and the gate must still pass with them present.
BR="$SB/benchmark/results/planted-run/runs/demo/agentspace/r1/workspace/AGENTSPACE"
mkdir -p "$BR"
printf '# planted id in local benchmark results: plan:%04d / iteration_%04d\n' 1 1 > "$BR/plan.md"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[pass] release-ready"
assert_output_not_contains "$OUT" "realized bookkeeping id"
rm -rf "$SB/benchmark/results/planted-run"

LATEST="$(ls -d "$SB"/skills/agentspace-update/versions/v* | sed 's|.*/v||' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"

# [11] negative: drop the rehearsal record of the latest version → gate must
# fail with a [11] finding (a new changelog without a PASSING rehearsal record
# is not release-ready)
REH="$SB/skills/agentspace-update/versions/v$LATEST/rehearsal.md"
[ -f "$REH" ] || fail "rehearsal record missing in snapshot — the gate's own baseline is broken"
mv "$REH" "$REH.bak"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[11]"
mv "$REH.bak" "$REH"

# [3] negative: drop the latest CHANGELOG's ## Summary line (verify [3]
# requires it)
CL="$SB/skills/agentspace-update/versions/v$LATEST/CHANGELOG.md"
grep -vF "## Summary" "$CL" > "$CL.tmp" && mv "$CL.tmp" "$CL"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[3]"
cp "$REPO/skills/agentspace-update/versions/v$LATEST/CHANGELOG.md" "$CL"

# [12] negative: a REALIZED canonical bookkeeping id planted in a tracked file
# must fail the realized-literal guard (self-hosting: the plugin repo runs
# under its own valveless gate — such a literal would block future edits).
# The id is constructed at runtime so THIS file stays clean.
T18="$SB/tests/t18-commit-gate.sh"
printf '# planted realized id for negative smoke: plan:%04d\n' 123 >> "$T18"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[12]"
assert_output_contains "$OUT" "[issue] realized bookkeeping id:"
assert_output_contains "$OUT" "planted realized id"
cp "$REPO/tests/t18-commit-gate.sh" "$T18"

# [12] negative, uppercase variant: the guard is case-insensitive (as the
# gate's message scan is) — an UPPERCASE realized id must fail it too
printf '# planted realized id for negative smoke: PLAN:%04d\n' 7 >> "$T18"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[12]"
assert_output_contains "$OUT" "realized bookkeeping id"
cp "$REPO/tests/t18-commit-gate.sh" "$T18"

# [4] reverse negative: a COMMIT_* constant declared in assets lib.sh but
# missing from the architecture snapshot must fail (forward pass alone cannot
# catch lib→arch drift)
LIB="$SB/skills/agentspace-init/assets/agentspace/scripts/lib.sh"
printf '\nreadonly COMMIT_NEGATIVE_PROBE="1" # planted\n' >> "$LIB"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "COMMIT_NEGATIVE_PROBE"
cp "$REPO/skills/agentspace-init/assets/agentspace/scripts/lib.sh" "$LIB"

# [14] negative: a ": " mapping indicator inside an unquoted SKILL.md
# description (the "candidates (a, b): they never block" class) must fail the
# frontmatter YAML check — the exact defect that shipped undetected before the
# check existed, because every other gate check is text-level only.
SKF="$SB/skills/agentspace/SKILL.md"
awk 'NR==3 { print $0 " smoke candidates (a, b): planted"; next } { print }' "$SKF" > "$SKF.tmp" \
  && mv "$SKF.tmp" "$SKF"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[14]"
assert_output_contains "$OUT" "invalid frontmatter YAML"
cp "$REPO/skills/agentspace/SKILL.md" "$SKF"

# [14] negative, length class: a description over 1000 characters (valid YAML,
# over the cap) must fail the same check — the cap value itself is guarded
# (1024 vs 1000 regressions pass silently without this case). v1.8.2 quotes
# every description (the active labels contain ": "), so the planted scalar
# must be a quoted string too: appending to a quoted line would be a YAML
# error and would exercise the syntax branch, not the length branch.
awk 'NR==3 { printf "description: \""; for (i = 0; i < 1050; i++) printf "x"; printf "\"\n"; next } { print }' "$SKF" > "$SKF.tmp" \
  && mv "$SKF.tmp" "$SKF"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[14]"
assert_output_contains "$OUT" "over 1000 chars"
cp "$REPO/skills/agentspace/SKILL.md" "$SKF"

# [13] negative: the gitignore region marker — the line update-assets.sh
# replace splits managed rules from the user's own rules on. Read from
# update-lib.sh so the asset and the constant are held to one spelling.
GI="$SB/skills/agentspace-init/assets/agentspace/.gitignore"
ULIB="$SB/skills/agentspace-update/scripts/update-lib.sh"
GI_MARKER="$(sed -n 's/^readonly UL_GITIGNORE_MARKER="\(.*\)"$/\1/p' "$ULIB")"
[ -n "$GI_MARKER" ] || fail "UL_GITIGNORE_MARKER unreadable from update-lib.sh"

# the marker dropped from the asset: every asset rule would count as managed
grep -vF -x -- "$GI_MARKER" "$GI" > "$GI.tmp" && mv "$GI.tmp" "$GI"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[13]"
assert_output_contains "$OUT" "exactly once (found 0)"
cp "$REPO/skills/agentspace-init/assets/agentspace/.gitignore" "$GI"

# the marker twice: the managed region would be ambiguous
printf '%s\n' "$GI_MARKER" >> "$GI"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[13]"
assert_output_contains "$OUT" "exactly once (found 2)"
cp "$REPO/skills/agentspace-init/assets/agentspace/.gitignore" "$GI"

# the marker renamed in the library only: the asset's marker no longer matches
# the one the update scripts look for
awk '/^readonly UL_GITIGNORE_MARKER=/ { print "readonly UL_GITIGNORE_MARKER=\"# ---- renamed marker for negative smoke ----\""; next } { print }' \
  "$ULIB" > "$ULIB.tmp" && mv "$ULIB.tmp" "$ULIB"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[13]"
assert_output_contains "$OUT" "exactly once (found 0)"
cp "$REPO/skills/agentspace-update/scripts/update-lib.sh" "$ULIB"

# [18] negative: a link broken in a shipped entry file is broken in every
# fresh workspace — the gate names it. The day-one pointer the update verifier
# tolerates (iterations.md -> iterations/latest) is not a finding.
EX="$SB/skills/agentspace-init/assets/agentspace/env.md"
printf '\nsee [gone](no-such-entry-file.md)\n' >> "$EX"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[18]"
assert_output_contains "$OUT" "env.md"$'\t'"no-such-entry-file.md"
cp "$REPO/skills/agentspace-init/assets/agentspace/env.md" "$EX"
# [18] negative, damaged-text class: a broken link behind an HTML comment that
# never closes is still seen — such a comment is content, not a comment
NU="$SB/skills/agentspace-init/assets/agentspace/notes.md"
printf '\n<!-- never closed\nsee [gone too](no-such-note-file.md)\n' >> "$NU"
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[fail]"
assert_output_contains "$OUT" "[18]"
assert_output_contains "$OUT" "notes.md"$'\t'"no-such-note-file.md"
cp "$REPO/skills/agentspace-init/assets/agentspace/notes.md" "$NU"

# planted defects all restored → the gate must pass again
OUT="$(bash "$SB/verify-release.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[pass] release-ready"

rm -rf "$SB"
echo "PASS t14"
