#!/usr/bin/env bash
# Close an active plan package: validate completion, update progress, move the
# package to plan/done and refresh the entry view and full index.
# Usage: complete-plan.sh <id> <done|failed|abandoned> "result"
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

ID="$(as_norm_id "${1:-}")"
STATUS_ARG="${2:-}"
RESULT="${3:-}"
case "$STATUS_ARG" in
  done|failed|abandoned) ;;
  *) as_die "Usage: complete-plan.sh <id> <done|failed|abandoned> \"result\"" ;;
esac
[ -n "$RESULT" ] || as_die "Usage: complete-plan.sh <id> <done|failed|abandoned> \"result\""

as_lock
PKG=""
for d in "$AS_ROOT"/plan/todo/"$ID"-*; do
  [ -d "$d" ] || continue
  [ -z "$PKG" ] || as_die "multiple todo packages exist for plan:$ID"
  PKG="$d"
done
[ -n "$PKG" ] || as_die "plan:$ID is not an open todo package"
if ! grep -qx 'status: active' "$PKG/progress.md"; then
  as_die "plan:$ID must be active before completion — run start-plan.sh $ID first"
fi
EXPECTED="$(as_row_cell "$AS_ROOT/plan/index.md" "$ID" 9)"
[ -n "$EXPECTED" ] && [ "$EXPECTED" != "-" ] || as_die "plan:$ID has no pinned contract hash"
OPEN_ITERS="$(awk -F'|' -v sec="$SEC_PROGRESS" -v pid="plan:$ID" '
  $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ {
    p=$3; gsub(/^ +| +$/, "", p)
    if (p == pid) n++
  }
  END { print n+0 }
' "$AS_ROOT/iterations.md" 2>/dev/null || true)"
[ "${OPEN_ITERS:-0}" -eq 0 ] || as_die "plan:$ID still has $OPEN_ITERS iteration(s) in progress — close them before completing the plan"
TOOL="$AS_ROOT/scripts/plan-check.py"
NOW="$(python3 "$TOOL" hash "$PKG/plan.md")"
[ "$NOW" = "$EXPECTED" ] || as_die "plan:$ID plan.md changed without an approved revision (pinned $EXPECTED, current $NOW); report to the user"
if ! CHECK="$(python3 "$TOOL" validate "$AS_ROOT" "$PKG" --phase complete --status "$STATUS_ARG" 2>&1)"; then
  printf '%s\n' "$CHECK" >&2
  as_die "plan:$ID failed completion validation"
fi
KIND="$(as_row_cell "$AS_ROOT/plan/index.md" "$ID" 3)"
TITLE_CELL="$(as_row_cell "$AS_ROOT/plan/index.md" "$ID" 4)"
DATE="$(as_today)"
RESULT_CELL="$(as_cell "$RESULT")"
RESULT_LOG="$(printf '%s' "$RESULT" | tr '\n\r\t' '   ')"
python3 "$TOOL" set-progress "$PKG/progress.md" "$STATUS_ARG" "$DATE"
as_append_to_section "$PKG/progress.md" "Log" "- $DATE closed ($STATUS_ARG): $RESULT_LOG"

BASE="$(basename "$PKG")"
TODO_REL="plan/todo/$BASE"
DONE_REL="plan/done/$BASE"
mv "$PKG" "$AS_ROOT/$DONE_REL"
DONE_LINK="$DONE_REL/plan.md"
as_remove_row "$AS_ROOT/plan.md" "$ID"
as_insert_row "$AS_ROOT/plan.md" "$SEC_DONE" \
  "| $ID | $KIND | $TITLE_CELL | $STATUS_ARG | $RESULT_CELL | $DATE | [$DONE_LINK]($DONE_LINK) |"
as_truncate_section "$AS_ROOT/plan.md" "$SEC_DONE" 10
IDX_LINK="$(as_index_link plan/index.md "$DONE_LINK")"
as_set_row_cells "$AS_ROOT/plan/index.md" "$ID" "plan/index.md row missing plan:$ID" \
  "5=$STATUS_ARG" "7=$DATE" "8=$RESULT_CELL" "10=[$IDX_LINK]($IDX_LINK)"

echo "plan:$ID $STATUS_ARG → $DONE_REL/"
if [ -f "$AS_ROOT/notes.md" ]; then
  echo "Next [SHOULD]: if the result transfers beyond this plan, write a note with source plan:$ID"
else
  echo "Note: light workspace has no notes module — run /agentspace-update to expand."
fi
as_commit_transition "plan: complete $ID" plan.md plan/index.md "$TODO_REL" "$DONE_REL"
