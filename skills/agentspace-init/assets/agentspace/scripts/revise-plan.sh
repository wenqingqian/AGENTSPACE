#!/usr/bin/env bash
# Apply a user-directed change to exactly one H2 section of an activated plan.md,
# record the instruction and hashes in revisions.md, and update the pinned hash.
# Usage: revise-plan.sh <id> --section <heading> --instruction <text> --content-file <path>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
shift || true
SECTION=""; INSTRUCTION=""; CONTENT_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --section) [ $# -ge 2 ] || as_die "--section needs a heading"; SECTION="$2"; shift 2 ;;
    --instruction) [ $# -ge 2 ] || as_die "--instruction needs text"; INSTRUCTION="$2"; shift 2 ;;
    --content-file) [ $# -ge 2 ] || as_die "--content-file needs a path"; CONTENT_FILE="$2"; shift 2 ;;
    *) as_die "unknown argument: $1" ;;
  esac
done
[ -n "$SECTION" ] && [ -n "$INSTRUCTION" ] && [ -n "$CONTENT_FILE" ] \
  || as_die "Usage: revise-plan.sh <id> --section <heading> --instruction <text> --content-file <path>"
[ -f "$CONTENT_FILE" ] || as_die "content file not found: $CONTENT_FILE"

as_lock
PKG=""
for d in "$AS_ROOT"/plan/todo/"$ID"-* "$AS_ROOT"/plan/done/"$ID"-*; do
  [ -d "$d" ] || continue
  [ -z "$PKG" ] || as_die "multiple packages exist for plan:$ID"
  PKG="$d"
done
[ -n "$PKG" ] || as_die "plan:$ID does not exist"
EXPECTED="$(as_row_cell "$AS_ROOT/plan/index.md" "$ID" 9)"
[ -n "$EXPECTED" ] && [ "$EXPECTED" != "-" ] || as_die "plan:$ID is not activated; edit the draft before start-plan.sh"
TOOL="$AS_ROOT/scripts/plan-check.py"
BEFORE="$(python3 "$TOOL" hash "$PKG/plan.md")"
[ "$BEFORE" = "$EXPECTED" ] || as_die "plan:$ID plan.md already differs from the pinned hash; report the drift to the user instead of revising automatically"
TMP_PLAN="$(mktemp "$AS_TMPDIR/plan.XXXXXXXX")"
python3 "$TOOL" replace-section "$PKG/plan.md" "$TMP_PLAN" "$SECTION" "$CONTENT_FILE" \
  || { rm -f "$TMP_PLAN"; as_die "could not replace section '$SECTION' in plan.md"; }
AFTER="$(python3 "$TOOL" hash "$TMP_PLAN")"
DATE="$(as_today)"
if [ ! -f "$PKG/revisions.md" ]; then
  PH_ID="$ID" PH_DATE="$DATE" as_fill_template "$AS_ROOT/templates/plan-revisions.md" "$PKG/revisions.md"
fi
NEXT="$(awk '/^### R[0-9]+/ { n++ } END { print n + 1 }' "$PKG/revisions.md")"
INSTR_ONE="$(printf '%s' "$INSTRUCTION" | tr '\n\r\t' '   ')"
SECTION_ONE="$(printf '%s' "$SECTION" | tr '\n\r\t' '   ')"
mv "$TMP_PLAN" "$PKG/plan.md"
printf '\n### R%s — %s — %s\n- User instruction: %s\n- Section: %s\n- Before: %s\n- After: %s\n' \
  "$NEXT" "$DATE" "$SECTION_ONE" "$INSTR_ONE" "$SECTION_ONE" "$BEFORE" "$AFTER" >> "$PKG/revisions.md"
as_set_row_cells "$AS_ROOT/plan/index.md" "$ID" "plan/index.md row missing plan:$ID" "9=$AFTER"

echo "plan:$ID revised section '$SECTION': ${BEFORE:0:12} → ${AFTER:0:12}"
as_commit_hint "plan: revise $ID" plan/index.md "$PKG/plan.md" "$PKG/revisions.md"
