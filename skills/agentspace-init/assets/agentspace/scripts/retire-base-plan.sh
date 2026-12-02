#!/usr/bin/env bash
# Retire a base plan: mark it superseded (optionally naming the
# successor) or retired (voided) in the plan/index.md Base row and drop it from
# the plan.md Base view. The FILE is never touched — retired base plans stay
# in plan/base/ as immutable history.
# Usage: retire-base-plan.sh <id> <replaced|voided> "reason" [--by NNNN]
#   Retiring is user-driven only: the agent reports an unimplementable or
#   incorrect base plan and the USER decides the direction change. --by (the
#   successor) must already be active — activate the successor first.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
KEY="base:$ID"
STATUS_ARG="${2:-}"
REASON="${3:-}"
BY_ARG=""
shift 3 || as_die "Usage: retire-base-plan.sh <id> <replaced|voided> \"reason\" [--by NNNN]"
while [ $# -gt 0 ]; do
  case "$1" in
    --by) [ $# -ge 2 ] || as_die "--by needs a value"; BY_ARG="$2"; shift 2 ;;
    *) as_die "unknown argument: $1 (Usage: retire-base-plan.sh <id> <replaced|voided> \"reason\" [--by NNNN])" ;;
  esac
done

case "$STATUS_ARG" in
  replaced) STATUS_CN="superseded" ;;
  voided)   STATUS_CN="retired" ;;
  *) as_die "Status must be replaced|voided" ;;
esac
[ -n "$REASON" ] || as_die "Usage: retire-base-plan.sh <id> <replaced|voided> \"reason\" [--by NNNN]"

STATE="$(as_row_cell "$AS_ROOT/plan/index.md" "$KEY" 4)"
[ -n "$STATE" ] || as_die "$KEY not found in plan/index.md Base section"
case "$STATUS_CN:$STATE" in
  superseded:active) ;;
  retired:active|"retired:pending review") ;;
  *) as_die "$KEY state is \"$STATE\" — only an active (or, for retired, a pending-review) base plan can be retired" ;;
esac
if [ "$STATUS_CN" = "superseded" ] && [ -z "$BY_ARG" ]; then
  as_die "superseded requires --by <successor id> (the new base plan that supersedes this one)"
fi

NOTE_CELL="$(as_cell "$REASON")"
if [ -n "$BY_ARG" ]; then
  BY_ID="$(as_norm_id "$BY_ARG")"
  [ "$BY_ID" != "$ID" ] || as_die "--by must name a DIFFERENT base plan (a successor cannot be itself)"
  BY_STATE="$(as_row_cell "$AS_ROOT/plan/index.md" "base:$BY_ID" 4)"
  [ "$BY_STATE" = "active" ] \
    || as_die "base:$BY_ID is \"$BY_STATE\" — the successor must already be active (activate it first)"
  NOTE_CELL="$NOTE_CELL → base:$BY_ID"
fi

as_lock

# plan/index.md Base row: state ($4) and note ($8).
as_set_row_cells "$AS_ROOT/plan/index.md" "$KEY" "index missing $KEY" \
  "4=$STATUS_CN" "8=$NOTE_CELL"

# Entry view: retired anchors leave the Base view (full history stays in the
# index; the file itself is never modified).
as_remove_row "$AS_ROOT/plan.md" "$KEY"

echo "$KEY → $STATUS_CN ($NOTE_CELL)"
echo "note: the base plan file stays in plan/base/ unchanged — retired base plans are immutable history"
as_commit_hint "base plan: retire $KEY" plan/index.md plan.md
