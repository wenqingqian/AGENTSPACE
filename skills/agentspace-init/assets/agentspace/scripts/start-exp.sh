#!/usr/bin/env bash
# Launch a registered experiment: move manual todo→doing, move row Todo→Doing
# in exp.md (Started = today), update exp/index.md state + link, rewrite the
# manual status line.
# Usage: start-exp.sh <id>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"

# Light-workspace guard (lib.sh): refuse before any read or mutation.
as_require_module exp.md exp

SRC=( "$AS_ROOT"/exp/todo/exp_"$ID"-*.md )
[ -e "${SRC[0]}" ] || as_die "exp_$ID not in exp/todo/ (does not exist, already running, or already completed)"

TITLE="$(as_row_cell "$AS_ROOT/exp.md" "$ID" 3)"
[ -n "$TITLE" ] || as_die "exp_$ID not found in exp.md Todo table"
DATE="$(as_today)"
DEST="exp/doing/$(basename "${SRC[0]}")"

# Validate all preconditions before first mutation
grep -qx "$STATUS_TODO" "${SRC[0]}" || as_die "exp_$ID status line is not $STATUS_TODO"

as_lock

# exp.md: Todo row → Doing row (link path rewritten to exp/doing/)
as_remove_row_section "$AS_ROOT/exp.md" "$SEC_TODO" "$ID"
as_insert_row "$AS_ROOT/exp.md" "$SEC_EXP_DOING" \
  "| $ID | $TITLE | $DATE | [$DEST]($DEST) |"

# exp/index.md: state todo→doing, link→doing ($4 $12). The link is relative to
# exp/index.md.
IDX_LINK="$(as_index_link exp/index.md "$DEST")"
as_set_row_cells "$AS_ROOT/exp/index.md" "$ID" "index missing exp_$ID" \
  "4=doing" "12=[$IDX_LINK]($IDX_LINK)"

# Move file + update status line (only after the table operations succeed)
mv "${SRC[0]}" "$AS_ROOT/$DEST"
as_replace_line "$AS_ROOT/$DEST" "$STATUS_TODO" "$STATUS_EXP_DOING"

echo "exp_$ID → doing ($DEST)"
echo "Next: full logs/results into exp/exp_data/exp_$ID/ (copy iteration data/ there too when the exp is linked); close with complete-exp.sh $ID <done|failed|abandoned> \"result\""
echo "Follow-up rounds under the same goal append into this exp (manual Rounds section + configs + data) — no new exp per round"
as_commit_hint "exp: launch $ID" exp.md exp/index.md exp/todo "$DEST"
