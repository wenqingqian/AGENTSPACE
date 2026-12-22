#!/usr/bin/env bash
# t62: v1 -> v2 ledger continuation tool (v1-to-v2.sh / v1_to_v2.py).
# Builds synthetic v1.10-style ledgers (own .git, flat plan files, open exp manual,
# open iteration row, notes with sources, user rules, registered host repo) and
# exercises --dry-run, dirty-tree refusal, --export, --in-place, tag/bundle
# history anchors and v2 re-run refusal.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

TMP_ROOT="$(mktemp -d /tmp/as-test-t62-XXXXXX)"
trap 'rm -rf "$TMP_ROOT"' EXIT
TOOL_SH="$REPO/skills/agentspace-update/scripts/v1-to-v2.sh"
TOOL_PY="$REPO/skills/agentspace-update/scripts/v1_to_v2.py"
PID1="plan:$(printf '%04d' 1)"
PID2="plan:$(printf '%04d' 2)"
PIDX="plan:$(printf '%04d' 9999)"
I1_DIR="iteration_$(printf '%04d' 1)"

git_q() { local d="$1"; shift; git -C "$d" -c user.name=test -c user.email=test@test "$@"; }

make_v1_fixture() {
  local root="$1"
  mkdir -p "$root/AGENTSPACE/plan/todo" "$root/AGENTSPACE/plan/done" \
    "$root/AGENTSPACE/exp/doing" "$root/AGENTSPACE/notes" \
    "$root/AGENTSPACE/iterations/$I1_DIR"
  printf '/AGENTSPACE/\n' > "$root/.gitignore"
  cat > "$root/AGENTS.md" <<'EOF'
# Fixture Project

## Custom Section

Keep this root line.

## AGENTSPACE

Legacy v1 workspace guidance.
EOF

  cat > "$root/AGENTSPACE/AGENTS.md" <<'EOF'
# AGENTSPACE Workspace

## agentspace mode
hybrid

## Project Overview

Fixture project overview.

## User Rules

- [MUST] Keep fixture user rule intact
EOF

  cat > "$root/AGENTSPACE/env.md" <<'EOF'
# Env — experiment environment

## Experiment environment

| Item | Value |
| --- | --- |
| Other | fixture env |
EOF

  local phys_root
  phys_root="$(cd "$root" && pwd -P)"
  cat > "$root/AGENTSPACE/.agentspace-repos" <<EOF
$phys_root
EOF

  cat > "$root/AGENTSPACE/plan/todo/0001-active-fixture-task.md" <<EOF
# ${PID1} active fixture task

> Status: active

## Goal

Finish the open fixture feature.

## Background

Started in v1 and must continue on v2.

## Change surface

lib/fixture.py

## Approach and steps

- [ ] wire continuation into the runner
- [ ] verify runner output
EOF

  cat > "$root/AGENTSPACE/plan/done/0002-finished-fixture-task.md" <<EOF
# ${PID2} finished fixture task

> Status: done

## Goal

Ship the v1 fixture fix.

## Result

Shipped doctor [17](some report only) audit and closed cleanly.
EOF

  cat > "$root/AGENTSPACE/exp/doing/0003-fixture-exp.md" <<'EOF'
# exp:0003 fixture metric survey

> Status: doing

## Goal

Measure fixture metric delta.

## Question

Does treatment beat baseline?

## Design

Compare baseline and treatment under fixed seed.
EOF

  cat > "$root/AGENTSPACE/iterations.md" <<EOF
# Iterations

## In progress

| ID | Plan | Summary | Started | Link |
| --- | --- | --- | --- | --- |
| 0001 | ${PID1} | open fixture iteration | 2026-12-01 | [readme](iterations/${I1_DIR}/readme.md) |

## Recently done (last 10)

| ID | Plan | Summary | Result | Completed | Link |
| --- | --- | --- | --- | --- | --- |
EOF

  printf '# Iteration 0001\n\nFixture iteration body.\n' > "$root/AGENTSPACE/iterations/$I1_DIR/readme.md"

  cat > "$root/AGENTSPACE/notes/note-keep.md" <<EOF
# Keep fixture note

> Source: ${PID1}

## Conclusion

Continuation keeps sourced notes.
EOF

  cat > "$root/AGENTSPACE/notes/note-orphan.md" <<EOF
# Orphan fixture note

> Source: ${PIDX}

## Conclusion

Source plan never migrated; archive only.
EOF

  git_q "$root/AGENTSPACE" init -q -b main
  git_q "$root/AGENTSPACE" add -A
  git_q "$root/AGENTSPACE" commit -qm "v1 fixture"

  git_q "$root" init -q -b main
  git_q "$root" add -A
  git_q "$root" commit -qm "host fixture"
}

assert_migrated_ledger() {
  local proj="$1"
  local ws="$proj/AGENTSPACE"
  [ -f "$ws/templates/plan-schema.json" ] || fail "v2 plan-schema.json missing in $ws"
  compgen -G "$ws/plan/0001-*" >/dev/null || fail "open plan 0001 did not keep claimed id"
  grep -q '^status: active' "$ws"/plan/0001-*/progress.md || fail "open plan 0001 not active"
  compgen -G "$ws/plan/0002-*" >/dev/null || fail "done plan 0002 not archived under id 0002"
  assert_contains "$ws/plan/index.md" "0002"
  assert_not_contains "$ws/plan/index.md" "](some report only)"
  [ "$(python3 -c 'import sys, glob; n=0
for p in glob.glob(sys.argv[1] + "/plan/*/progress.md"):
 t=open(p).read(); pm=p.replace("progress.md","plan.md")
 if "status: active" in t and "kind: exp-plan" in open(pm).read(): n+=1
print(n)' "$ws")" = "1" ] || fail "expected exactly one active exp-plan"
  local exp_pkg
  exp_pkg="$(dirname "$(grep -l '^kind: exp-plan' "$ws"/plan/todo/*/plan.md)")"
  case "$(basename "$exp_pkg")" in 0001-*|0002-*) fail "exp-plan collided with claimed v1 plan id: $exp_pkg" ;; esac
  assert_contains "$ws/AGENTS.md" "Keep fixture user rule intact"
  [ -f "$ws/notes/note-keep.md" ] || fail "sourced note not carried"
  [ ! -f "$ws/notes/note-orphan.md" ] || fail "orphan note with missing source must stay archived only"
  assert_contains "$ws/notes/note-keep.md" "> Source: $PID1"
  assert_contains "$ws/notes/note-keep.md" "> Current:"
  [ -d "$ws/iterations/$I1_DIR" ] || fail "open iteration not recreated"
  assert_contains "$proj/AGENTS.md" "Keep this root line."
  assert_not_contains "$proj/AGENTS.md" "Legacy v1 workspace guidance."
  git -C "$ws" rev-parse --verify pre-v2-migration >/dev/null || fail "pre-v2-migration tag missing in $ws"
  git -C "$ws" show "pre-v2-migration:plan/todo/0001-active-fixture-task.md" | grep -q "active fixture task" \
    || fail "original open plan not readable from tag in $ws"
}

# --- A: dry-run, dirty refusal, export -----------------------------------------
A="$TMP_ROOT/src-a"
make_v1_fixture "$A"

echo "uncommitted fixture edit" >> "$A/AGENTSPACE/env.md"
assert_fails python3 "$TOOL_PY" "$A" --in-place
[ ! -f "$A/AGENTSPACE/templates/plan-schema.json" ] || fail "dirty refusal still migrated ledger"
git_q "$A/AGENTSPACE" checkout -- env.md

out="$(bash "$TOOL_SH" "$A" --in-place --dry-run)"
assert_output_contains "$out" "dry-run OK"
[ ! -f "$A/AGENTSPACE/templates/plan-schema.json" ] || fail "dry-run wrote workspace files"
[ -z "$(git -C "$A/AGENTSPACE" tag -l pre-v2-migration)" ] || fail "dry-run created git tag"

out="$(bash "$TOOL_SH" "$A" --export "$TMP_ROOT/export-b")"
assert_output_contains "$out" "doctor: 0 issues"
[ ! -f "$A/AGENTSPACE/templates/plan-schema.json" ] || fail "export modified source ledger layout"
[ -z "$(git -C "$A/AGENTSPACE" status --porcelain)" ] || fail "export dirtied source git status"
compgen -G "$A/AGENTSPACE-pre-v2-"*.bundle >/dev/null || fail "export bundle missing next to source"
assert_migrated_ledger "$TMP_ROOT/export-b"

# --- C: in-place on a fresh v1 fixture -----------------------------------------
C="$TMP_ROOT/src-c"
make_v1_fixture "$C"
out="$(python3 "$TOOL_PY" "$C" --in-place)"
assert_output_contains "$out" "doctor: 0 issues"
assert_migrated_ledger "$C"
git -C "$C/AGENTSPACE" rev-parse --verify pre-v2-migration >/dev/null || fail "pre-v2-migration tag missing"
git -C "$C/AGENTSPACE" show pre-v2-migration:exp/doing/0003-fixture-exp.md >/dev/null 2>&1 \
  || git -C "$C/AGENTSPACE" show pre-v2-migration:iterations.md >/dev/null 2>&1 \
  || fail "archived v1 files not readable from pre-v2-migration tag"
git -C "$C/AGENTSPACE" show pre-v2-migration:plan/todo/0001-active-fixture-task.md | grep -q "active fixture task" \
  || fail "original open plan not readable from tag"
bundle_c="$(ls "$C"/AGENTSPACE-pre-v2-*.bundle)"
git -C "$C/AGENTSPACE" bundle verify "$bundle_c" >/dev/null || fail "bundle verification failed"
assert_fails python3 "$TOOL_PY" "$C" --in-place

echo "PASS t62"
