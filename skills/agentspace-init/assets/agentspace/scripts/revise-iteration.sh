#!/usr/bin/env bash
# Correct a script-maintained iteration Summary/Result cell without hand-editing
# the entry views. The readme is the source of truth; this verb updates
# iterations.md (the correct column for its current table) and iterations/index.md,
# appends a correction line with evidence to the readme Log, and leaves the
# readme body untouched.
#
# Usage: revise-iteration.sh <id> [--summary "…"] [--result "…"] --evidence <source> [--dry-run]
#
# --result is accepted only for a closed iteration (the In progress table has
# no Result column). --evidence is required; it names the verifying source
# (sha / path:line / document). A repeated run with the same values and the
# same correction line is a no-op ("nothing"). --dry-run prints the planned
# change and writes nothing (no lock is taken).
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID=""
SUMMARY=""
RESULT=""
EVIDENCE=""
DRY=0
HAVE_SUMMARY=0
HAVE_RESULT=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --summary) [ $# -ge 2 ] || as_die "--summary needs a value"; SUMMARY="$2"; HAVE_SUMMARY=1; shift 2 ;;
    --result)  [ $# -ge 2 ] || as_die "--result needs a value"; RESULT="$2"; HAVE_RESULT=1; shift 2 ;;
    --evidence)[ $# -ge 2 ] || as_die "--evidence needs a value"; EVIDENCE="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --no-commit) AS_NO_COMMIT=1; shift ;;
    -h|--help) as_die "Usage: revise-iteration.sh <id> [--summary \"…\"] [--result \"…\"] --evidence <source> [--dry-run]" ;;
    *) [ -z "$ID" ] || as_die "unknown argument: $1"; ID="$1"; shift ;;
  esac
done

[ -n "$ID" ] || as_die "Usage: revise-iteration.sh <id> [--summary \"…\"] [--result \"…\"] --evidence <source> [--dry-run]"
ID="$(as_norm_id "$ID")"
[ "$HAVE_SUMMARY" -eq 1 ] || [ "$HAVE_RESULT" -eq 1 ] || as_die "at least one of --summary / --result is required"
[ -n "$EVIDENCE" ] || as_die "--evidence is required (sha / path:line / document)"

README="$AS_ROOT/iterations/iteration_$ID/readme.md"
[ -f "$README" ] || as_die "iteration_$ID does not exist"
[ -f "$AS_ROOT/iterations/index.md" ] || as_die "iterations/index.md is missing"
[ -f "$AS_ROOT/iterations.md" ] || as_die "iterations.md is missing"

# iterations/index.md columns: ID|Plan|Summary|Status|Started|Completed|Result|Link;
# awk -F'|' sees the leading empty field, so Status is column 5 (v1.8.2 fixes the
# v1.8.1 off-by-one that compared the Summary cell instead).
STATE="$(as_row_cell "$AS_ROOT/iterations/index.md" "$ID" 5 2>/dev/null || true)"
[ -n "$STATE" ] || as_die "iteration_$ID not found in iterations/index.md"
if [ "$HAVE_RESULT" -eq 1 ] && [ "$STATE" = "in progress" ]; then
  as_die "iteration_$ID is still in progress — close it first; the In progress table has no Result column"
fi

H1="$(sed -n '1s/^# iteration_[0-9][0-9]*[[:space:]]*//p' "$README" | sed 's/[[:space:]]*$//')"
SECTION="$(awk -v id="$ID" '/^## / { sec=$0 } $0 ~ ("^\\| *" id " *\\|") { print sec; exit }' "$AS_ROOT/iterations.md")"
[ -n "$SECTION" ] || as_die "iteration_$ID not found in iterations.md"

if [ "$HAVE_SUMMARY" -eq 1 ] && [ -n "$H1" ] && [ "$SUMMARY" != "$H1" ]; then
  echo "note: --summary differs from the readme H1 (\"$H1\"); the readme stays the source of truth" >&2
fi

SUMMARY_CELL="$(as_cell "$SUMMARY")"
RESULT_CELL="$(as_cell "$RESULT")"
CURRENT_SUMMARY="$(as_row_cell "$AS_ROOT/iterations/index.md" "$ID" 4 2>/dev/null || true)"
CURRENT_RESULT="$(as_row_cell "$AS_ROOT/iterations/index.md" "$ID" 8 2>/dev/null || true)"

CHANGE=""
[ "$HAVE_SUMMARY" -eq 1 ] && CHANGE="summary -> $SUMMARY"
[ "$HAVE_RESULT" -eq 1 ] && CHANGE="${CHANGE:+$CHANGE; }result -> $RESULT"
CORRECTION="- $(as_today) corrected: $CHANGE (evidence: $EVIDENCE)"

same=1
[ "$HAVE_SUMMARY" -eq 1 ] && [ "$CURRENT_SUMMARY" != "$SUMMARY" ] && same=0
[ "$HAVE_RESULT" -eq 1 ] && [ "$CURRENT_RESULT" != "$RESULT" ] && same=0
if grep -Fqx -- "$CORRECTION" "$README"; then
  if [ "$same" -eq 1 ]; then
    echo "nothing"
    exit 0
  fi
fi

if [ "$DRY" -eq 1 ]; then
  printf 'DRY-RUN iteration_%s: %s\n' "$ID" "$CHANGE"
  exit 0
fi

as_lock
same=1
[ "$HAVE_SUMMARY" -eq 1 ] && [ "$CURRENT_SUMMARY" != "$SUMMARY" ] && same=0
[ "$HAVE_RESULT" -eq 1 ] && [ "$CURRENT_RESULT" != "$RESULT" ] && same=0
if [ "$same" -eq 1 ] && grep -Fqx -- "$CORRECTION" "$README"; then
  echo "nothing"
  exit 0
fi

if [ "$HAVE_SUMMARY" -eq 1 ]; then
  as_set_row_cells "$AS_ROOT/iterations/index.md" "$ID" "iterations/index.md missing iteration_$ID" \
    "4=$SUMMARY_CELL"
  # Both iterations.md tables carry Summary at column 4 (In progress and Recently done).
  as_set_row_cells "$AS_ROOT/iterations.md" "$ID" "iterations.md missing iteration_$ID" "4=$SUMMARY_CELL"
fi
if [ "$HAVE_RESULT" -eq 1 ]; then
  as_set_row_cells "$AS_ROOT/iterations/index.md" "$ID" "iterations/index.md missing iteration_$ID" \
    "8=$RESULT_CELL"
  case "$SECTION" in
    "## Recently done"*) as_set_row_cells "$AS_ROOT/iterations.md" "$ID" "iterations.md missing iteration_$ID" "5=$RESULT_CELL" ;;
    *) as_die "iteration_$ID is not in the Recently done table but has a Result — close it first" ;;
  esac
fi

if grep -qx '## Log' "$README"; then
  as_append_to_section "$README" "Log" "$CORRECTION"
else
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  { cat "$README"; printf '> correction: %s corrected: %s (evidence: %s)\n' "$(as_today)" "$CHANGE" "$EVIDENCE"; } > "$tmp"
  as_atomic_write "$README" "$tmp"
fi

echo "revised iteration_$ID: $CHANGE"
as_commit_transition "iteration: revise $ID" iterations.md iterations/index.md "iterations/iteration_$ID/readme.md"
