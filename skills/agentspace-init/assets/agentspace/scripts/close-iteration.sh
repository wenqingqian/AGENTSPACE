#!/usr/bin/env bash
# Close an iteration: move its row from In progress to Recently done (truncate to 10),
# update iterations/index.md status/result, freeze readme and append close log.
# Usage: close-iteration.sh <id> "result"
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

ID="$(as_norm_id "${1:-}")"
RESULT="${2:-}"
[ -n "$RESULT" ] || as_die "Usage: close-iteration.sh <id> \"result\""

# Light-workspace guard (lib.sh): refuse before any read or mutation.
as_require_module iterations.md iterations

DIR="iterations/iteration_$ID"
README="$AS_ROOT/$DIR/readme.md"
[ -f "$README" ] || as_die "iteration_$ID does not exist"
# Gate: exact match on status line
grep -qx "$STATUS_PROGRESS" "$README" || as_die "iteration_$ID is not in progress (already closed or status anomaly) — close reads the readme '> Status:' line; if you pre-filled the readme, set its status line back to '> Status: in progress' first"
# Gate: results section carries a real conclusion (non-comment content —
# keeping the template guidance comments is fine, they are not content)
if ! as_section_filled "$README" "Result"; then
  as_die "Results section is empty: $README — write the conclusion under '## Result' (template guidance comments don't count as content)"
fi

PLANREF="$(as_row_cell "$AS_ROOT/iterations.md" "$ID" 3)"
TITLE="$(as_row_cell "$AS_ROOT/iterations.md" "$ID" 4)"
[ -n "$TITLE" ] || as_die "iteration_$ID not found in the iterations.md In progress table"
DATE="$(as_today)"
RESULT_CELL="$(as_cell "$RESULT")"

as_lock

# F3+F4 (audit): record host end commit BEFORE mutations (best-effort metadata;
# guards make failure impossible under lock). Inserted BELOW the start line when present.
HOST_HEAD="$(as_host_head)"
if [ -n "$HOST_HEAD" ] && grep -q '^## Environment$' "$README" \
   && ! grep -q '^> host end commit: ' "$README"; then
  if grep -q '^> host start commit: ' "$README"; then
    as_insert_after_prefix "$README" "> host start commit: " "> host end commit: $HOST_HEAD"
  else
    as_insert_after "$README" "## Environment" "> host end commit: $HOST_HEAD"
  fi
fi

# Code diffs are replayed from the host start/end commits in Environment
# (`git -C <host> diff <start>..<end>`); nothing is written under data/ because
# iterations/*/data/ is gitignored and never committed to the ledger.

# iterations.md: remove the In progress row, insert into Recently done, truncate to 10
as_remove_row "$AS_ROOT/iterations.md" "$ID"
as_insert_row "$AS_ROOT/iterations.md" "$SEC_RECENT" \
  "| $ID | $PLANREF | $TITLE | $RESULT_CELL | $DATE | [$DIR/readme.md]($DIR/readme.md) |"
as_truncate_section "$AS_ROOT/iterations.md" "$SEC_RECENT" 10

# iterations/index.md: status / completed date / result.
as_set_row_cells "$AS_ROOT/iterations/index.md" "$ID" "iterations/index.md missing iteration_$ID" \
  "5=done" "7=$DATE" "8=$RESULT_CELL"

# Atomic: replace status line + append close log in single awk pass
tmp2="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
awk -v status_old="$STATUS_PROGRESS" -v status_new="> Status: done ($DATE)" -v log_line="- $DATE closed: $RESULT_CELL" '
  $0 == status_old && !done { print status_new; done=1; next }
  { print }
  END {
    if (!done) exit 3
    print log_line
  }
' "$README" > "$tmp2" || { rm -f "$tmp2"; as_die "readme status line $STATUS_PROGRESS not found"; }
as_atomic_write "$README" "$tmp2"

# Write the closed iteration result back to the parent plan's progress.md Log so
# progress.md stays the single daily status surface without manual re-typing.
RESULT_LOG="$(printf '%s' "$RESULT" | tr '\n\r\t' '   ')"
PLAN_NUM="$(printf '%s' "$PLANREF" | grep -oE '[0-9]+' || true)"
PROGRESS=""
COMMIT_PATHS=(iterations.md iterations/index.md "$DIR/readme.md")
if [ -n "$PLAN_NUM" ]; then
  for pd in "$AS_ROOT"/plan/todo/"$PLAN_NUM"-* "$AS_ROOT"/plan/done/"$PLAN_NUM"-*; do
    if [ -f "$pd/progress.md" ]; then PROGRESS="$pd/progress.md"; break; fi
  done
fi
if [ -n "$PROGRESS" ] && grep -qx '## Log' "$PROGRESS"; then
  as_append_to_section "$PROGRESS" "Log" "- $DATE iteration_$ID closed: $RESULT_LOG"
  COMMIT_PATHS+=("${PROGRESS#$AS_ROOT/}")
  echo "progress.md updated with closed iteration result → ${PROGRESS#$AS_ROOT/}"
fi

echo "iteration_$ID closed → $DIR/readme.md (frozen)"
echo "Next [SHOULD]: if the result holds transferable lessons, write a note (templates/note.md) with source iteration_$ID, back-linking this readme in Details"
as_commit_transition "iteration: close $ID" "${COMMIT_PATHS[@]}"
