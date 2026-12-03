#!/usr/bin/env bash
# Create a new base plan (direction anchor): allocate the base counter,
# instantiate plan/base/NNNN-slug.md as a pending-review draft, insert a row in the
# plan.md Base table, append to the plan/index.md Base section.
# Usage: new-base-plan.sh "Direction title"
#   Creation is user-driven and review-gated: after this script the agent
#   fills the draft (Direction/Constraints/Boundaries), then ENDS THE SESSION so the user can
#   review the file with inline comments — never the agent-plan-mode review.
#   The file is mutable while pending review; activation (activate-base-plan.sh, next
#   session, explicit user approval only) pins its checksum and freezes it.
#   The title slug contract is the same as new-plan.sh.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

TITLE="${1:-}"
[ -n "$TITLE" ] || as_die "Usage: new-base-plan.sh \"Direction title\""

SLUG="$(as_slug_of "$TITLE" base)"

# Lock BEFORE id allocation (t21 contract — same critical-section shape as
# new-plan/new-exp).
as_lock

ID="$(as_next_base_id)"
DATE="$(as_today)"
CELL="$(as_cell "$TITLE")"
FILE="plan/base/${ID}-${SLUG}.md"
[ -e "$AS_ROOT/$FILE" ] && as_die "$FILE already exists (id allocation collision — report it to the user)"

PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/base-plan.md" "$AS_ROOT/$FILE"

# Entry view: newest first inside the Base section (same shape as Todo).
as_insert_row "$AS_ROOT/plan.md" "$SEC_BASE" \
  "| base:$ID | $CELL | pending review | $DATE | [$FILE]($FILE) |"

# Full index: Base section, chronological append. 8 columns; Reviewed/Checksum/Notes
# stay empty until activation / retirement. The link is relative to plan/index.md.
IDX_LINK="$(as_index_link plan/index.md "$FILE")"
as_append_to_section "$AS_ROOT/plan/index.md" "$SEC_BASE" \
  "| base:$ID | $CELL | pending review | $DATE |  |  |  | [$IDX_LINK]($IDX_LINK) |"

echo "base:$ID pending review → $FILE"
echo "Next: fill the Direction/Constraints/Boundaries sections in that file (the draft is mutable until activation)"
echo "Next [MUST]: base-plan creation and edits must go to the user for review — once written, END this session and ask the user to comment in that file (never the agent plan-mode review). After the user approves (next session) run activate-base-plan.sh $ID"
as_commit_hint "base plan: open base:$ID" plan.md plan/index.md "$FILE"
