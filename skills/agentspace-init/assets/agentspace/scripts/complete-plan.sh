#!/usr/bin/env bash
# Complete a plan: move file todo→done, update doc header status,
# remove Todo row from plan.md + insert into Done table (truncate to 10),
# update plan/index.md status/result.
# Usage: complete-plan.sh <id> <done|failed|abandoned> "result"
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
STATUS_ARG="${2:-}"
RESULT="${3:-}"

case "$STATUS_ARG" in
  done)       STATUS_CN="done" ;;
  failed)     STATUS_CN="failed" ;;
  abandoned)  STATUS_CN="abandoned" ;;
  *) as_die "Status must be done|failed|abandoned" ;;
esac
[ -n "$RESULT" ] || as_die "Usage: complete-plan.sh <id> <done|failed|abandoned> \"result\""

SRC=( "$AS_ROOT"/plan/todo/"$ID"-*.md )
[ -e "${SRC[0]}" ] || as_die "plan:$ID not in plan/todo/ (does not exist or already completed)"

TITLE="$(as_row_cell "$AS_ROOT/plan.md" "$ID" 3)"
[ -n "$TITLE" ] || as_die "plan:$ID not found in plan.md Todo table"
DATE="$(as_today)"
RESULT_CELL="$(as_cell "$RESULT")"

DEST="plan/done/$(basename "${SRC[0]}")"

# Validate all preconditions before first mutation
grep -qx "$STATUS_TODO" "${SRC[0]}" || as_die "plan:$ID status line is not $STATUS_TODO"
# Gate: results section carries a real conclusion (non-comment content —
# keeping the template guidance comments is fine, they are not content)
if ! as_section_filled "${SRC[0]}" "Result"; then
  as_die "Results section is empty: ${SRC[0]} — write the one-line conclusion under '## Result' (template guidance comments don't count as content)"
fi
# A plan is done only when its iterations are done (audit feedback): the
# In-progress table must not still reference this plan. Full edition only —
# a light workspace has no iterations module.
if [ -f "$AS_ROOT/iterations.md" ]; then
  open_iters="$(awk -F'|' -v sec="$SEC_PROGRESS" -v pid="plan:$ID" '
    $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
    /^## / { f=0 }
    f && /^\| [0-9]/ {
      c=$3; gsub(/^ +| +$/, "", c)
      if (index(c, pid)) n++
    }
    END { print n+0 }
  ' "$AS_ROOT/iterations.md" 2>/dev/null || true)"
  [ "${open_iters:-0}" -eq 0 ] || as_die "plan:$ID still has $open_iters iteration(s) in the In progress table — close them first: scripts/close-iteration.sh <id> \"result\""
fi

as_lock

# plan.md: update tables (remove Todo → insert Done → truncate)
as_remove_row "$AS_ROOT/plan.md" "$ID"
as_insert_row "$AS_ROOT/plan.md" "$SEC_DONE" \
  "| $ID | $TITLE | $STATUS_CN | $RESULT_CELL | $DATE | [$DEST]($DEST) |"
as_truncate_section "$AS_ROOT/plan.md" "$SEC_DONE" 10

# plan/index.md: status / completed date / result / link ($4 $7 $8 $9; $5=Base
# stays untouched). The link is relative to plan/index.md.
IDX_LINK="$(as_index_link plan/index.md "$DEST")"
as_set_row_cells "$AS_ROOT/plan/index.md" "$ID" "index missing plan:$ID" \
  "4=$STATUS_CN" "7=$DATE" "8=$RESULT_CELL" "9=[$IDX_LINK]($IDX_LINK)"

# Move file + update status line (only after above operations succeed)
mv "${SRC[0]}" "$AS_ROOT/$DEST"
as_replace_line "$AS_ROOT/$DEST" "$STATUS_TODO" "> Status: $STATUS_CN ($DATE)"

echo "plan:$ID → $STATUS_CN ($DEST)"
# Soft reminder: linked open experiments survive a plan's closure (an exp may
# outlive its plan); reverse lookup on the exp/index.md Plan column. Escape-
# aware read (\| shielded before the -F'|' split), same as status.sh.
_RE="$(printf '\037')"
OPEN_EXPS="$(sed "s/\\\\|/$_RE/g" "$AS_ROOT/exp/index.md" 2>/dev/null | awk -F'|' -v pid="plan:$ID" '
  /^\| [0-9]/ {
    pl=$5; gsub(/^ +| +$/, "", pl); state=$4; gsub(/^ +| +$/, "", state)
    if (index(pl, pid) && (state == "todo" || state == "doing")) n++
  }
  END { print n+0 }
' || true)"
if [ "${OPEN_EXPS:-0}" -gt 0 ]; then
  echo "note: $OPEN_EXPS linked open experiment(s) reference plan:$ID — they stay open (an exp may outlive its plan); remember to close them separately"
fi
# v0.3.2: lesson distillation upgraded from SHOULD to MUST — every completed
# plan's transferable lessons must land in notes/ before the milestone commit.
# Light workspaces (plan module only) have no notes module: the MUST adapts to
# the plan doc's own Result section and the commit hint drops the notes paths
# (git add on absent paths would error).
if [ -f "$AS_ROOT/notes.md" ]; then
  echo "Next [MUST]: review this plan's iterations (Result / code diff) and distill transferable lessons into notes with source plan:$ID"
  as_commit_hint "plan: complete $ID + notes" plan.md plan/index.md "plan/todo/$(basename "${SRC[0]}")" "$DEST" notes.md notes/
else
  echo "Next: light workspace (no iterations/notes module) — record transferable lessons in the plan doc's Result section with source plan:$ID"
  as_commit_hint "plan: complete $ID" plan.md plan/index.md "plan/todo/$(basename "${SRC[0]}")" "$DEST"
fi
