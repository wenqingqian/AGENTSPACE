#!/usr/bin/env bash
# Activate a todo plan package: validate the contract/progress/content skeleton,
# pin the plan.md SHA-256 in plan/index.md and switch the plan to active.
# Usage: start-plan.sh <id>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

ID="$(as_norm_id "${1:-}")"
as_lock
PKG=""
for d in "$AS_ROOT"/plan/todo/"$ID"-*; do
  [ -d "$d" ] || continue
  [ -z "$PKG" ] || as_die "multiple todo packages exist for plan:$ID"
  PKG="$d"
done
[ -n "$PKG" ] || as_die "plan:$ID does not exist in plan/todo/"
EXPECTED="$(as_row_cell "$AS_ROOT/plan/index.md" "$ID" 9)"
[ "$EXPECTED" = "-" ] || [ -z "$EXPECTED" ] || as_die "plan:$ID is already activated (contract hash present)"
if ! grep -qx 'status: todo' "$PKG/progress.md"; then
  as_die "plan:$ID progress status is not todo — start only a new todo package"
fi
TOOL="$AS_ROOT/scripts/plan-check.py"
if ! CHECK="$(python3 "$TOOL" validate "$AS_ROOT" "$PKG" --phase ready 2>&1)"; then
  printf '%s\n' "$CHECK" >&2
  as_die "plan:$ID failed ready validation"
fi
DATE="$(as_today)"
HASH="$(python3 "$TOOL" hash "$PKG/plan.md")"
python3 "$TOOL" set-progress "$PKG/progress.md" active "$DATE"
as_set_row_cells "$AS_ROOT/plan.md" "$ID" "plan.md Todo row missing plan:$ID" "5=active"
as_set_row_cells "$AS_ROOT/plan/index.md" "$ID" "plan/index.md row missing plan:$ID" "5=active" "9=$HASH"

echo "plan:$ID active — plan.md pinned at $HASH"
echo "plan.md is now user-owned and read-only to the agent; propose changes in progress.md."
as_commit_transition "plan: start $ID" plan.md plan/index.md "${PKG#$AS_ROOT/}"
