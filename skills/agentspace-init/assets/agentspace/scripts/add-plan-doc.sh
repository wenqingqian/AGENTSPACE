#!/usr/bin/env bash
# Add one allow-listed optional document to a plan package from its v2 template.
# Usage: add-plan-doc.sh <id> <design|research|report>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
DOC="${2:-}"
case "$DOC" in design|research|report) ;; *) as_die "Usage: add-plan-doc.sh <id> <design|research|report>" ;; esac
[ $# -eq 2 ] || as_die "Usage: add-plan-doc.sh <id> <design|research|report>"

as_lock
PKG=""
for d in "$AS_ROOT"/plan/todo/"$ID"-* "$AS_ROOT"/plan/done/"$ID"-*; do
  [ -d "$d" ] || continue
  [ -z "$PKG" ] || as_die "multiple packages exist for plan:$ID"
  PKG="$d"
done
[ -n "$PKG" ] || as_die "plan:$ID does not exist"
TARGET="$PKG/$DOC.md"
[ ! -e "$TARGET" ] || as_die "plan:$ID already has $DOC.md"
KIND="$(sed -n 's/^kind: //p' "$PKG/plan.md" | head -1)"
[ -n "$KIND" ] || as_die "plan:$ID plan.md has no kind"
TOOL="$AS_ROOT/scripts/plan-check.py"
case "$DOC" in
  design) TEMPLATE="plan-design.md" ;;
  research) TEMPLATE="plan-research.md" ;;
  report) TEMPLATE="$(python3 "$TOOL" template "$AS_ROOT" "$KIND" report)" ;;
esac
PH_ID="$ID" PH_DATE="$(as_today)" as_fill_template "$AS_ROOT/templates/$TEMPLATE" "$TARGET"

echo "$DOC.md added → ${PKG#$AS_ROOT/}/$DOC.md"
as_commit_hint "plan: add $DOC to $ID" "${PKG#$AS_ROOT/}/$DOC.md"
