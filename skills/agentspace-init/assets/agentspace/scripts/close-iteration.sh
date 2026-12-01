#!/usr/bin/env bash
# Close an iteration: move its row from In progress to Recently done (truncate to 10),
# update iterations/index.md status/result, freeze readme and append close log.
# Usage: close-iteration.sh <id> "result"
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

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

# Auto-collect the host code diff (best-effort metadata): the start/end commits
# recorded at creation/close delimit this iteration's window; save `git diff
# start..end` to data/ when non-empty. No git host / missing commits / empty
# diff → silently skip (guards keep failure impossible under lock).
# {4,40}: as_host_head writes `git rev-parse --short HEAD`, whose abbrev honors
# core.abbrev (floor 4) — a {7,40} reader would silently skip short SHAs.
START="$(grep -E '^> host start commit: [0-9a-f]+' "$README" | head -1 | grep -oE '[0-9a-f]{4,40}' || true)"
END="$(grep -E '^> host end commit: [0-9a-f]+' "$README" | head -1 | grep -oE '[0-9a-f]{4,40}' || true)"
if [ -n "$START" ] && [ -n "$END" ] && [ "$START" != "$END" ] \
   && git -C "$AS_ROOT/.." rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  [ -d "$AS_ROOT/$DIR/data" ] || mkdir -p "$AS_ROOT/$DIR/data"
  PATCH="$AS_ROOT/$DIR/data/diff-$START..$END.patch"
  if git -C "$AS_ROOT/.." diff "$START".."$END" > "$PATCH" 2>/dev/null && [ -s "$PATCH" ]; then
    echo "code diff saved → $DIR/data/diff-$START..$END.patch"
  else
    rm -f "$PATCH"
  fi
fi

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

echo "iteration_$ID closed → $DIR/readme.md (frozen)"
# Soft reminder: linked open experiments keep their full record in exp_data
# (reverse lookup on the exp/index.md Iteration column; report-only). The read
# is escape-aware (\| in titles shielded before the -F'|' split) — same
# discipline as status.sh's exp event stream.
_RE="$(printf '\037')"
OPEN_EXPS="$(sed "s/\\\\|/$_RE/g" "$AS_ROOT/exp/index.md" 2>/dev/null | awk -F'|' -v iid="iteration_$ID" '
  /^\| [0-9]/ {
    iter=$6; gsub(/^ +| +$/, "", iter); state=$4; gsub(/^ +| +$/, "", state)
    if (index(iter, iid) && (state == "todo" || state == "doing")) n++
  }
  END { print n+0 }
' || true)"
if [ "${OPEN_EXPS:-0}" -gt 0 ]; then
  echo "note: $OPEN_EXPS linked open experiment(s) reference iteration_$ID — copy this iteration's data/ artifacts into exp/exp_data/exp_*/ before closing the exp"
fi
echo "Next [SHOULD]: if the result holds transferable lessons, write a note (templates/note.md) with source iteration_$ID, back-linking this readme in Details"
as_commit_hint "iteration: close $ID" iterations.md iterations/index.md "$DIR/readme.md"
