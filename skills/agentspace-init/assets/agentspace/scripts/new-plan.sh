#!/usr/bin/env bash
# Create a v2 plan package: allocate a global id, instantiate the kind-specific
# contract/progress templates, required content directories and view rows.
# Usage: new-plan.sh "Plan title" [--kind dev|exp] [--claim NNNN]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

TITLE="${1:-}"
[ -n "$TITLE" ] || as_die "Usage: new-plan.sh \"Plan title\" [--kind dev|exp] [--claim NNNN]"
shift || true

KIND="dev-plan"; CLAIM_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --kind)
      [ $# -ge 2 ] || as_die "--kind needs dev or exp"
      case "$2" in
        dev|dev-plan) KIND="dev-plan" ;;
        exp|exp-plan) KIND="exp-plan" ;;
        *) as_die "--kind must be dev or exp: $2" ;;
      esac
      shift 2
      ;;
    --claim) [ $# -ge 2 ] || as_die "--claim needs a value"; CLAIM_ARG="$2"; shift 2 ;;
    *) as_die "unknown argument: $1 (Usage: new-plan.sh \"Plan title\" [--kind dev|exp] [--claim NNNN])" ;;
  esac
done

SLUG="$(as_slug_of "$TITLE" plan)"
TOOL="$AS_ROOT/scripts/plan-check.py"
PLAN_TMPL="$(python3 "$TOOL" template "$AS_ROOT" "$KIND" plan)"
PROGRESS_TMPL="$(python3 "$TOOL" template "$AS_ROOT" "$KIND" progress)"
REPORT_TMPL="$(python3 "$TOOL" template "$AS_ROOT" "$KIND" report)"
[ -f "$AS_ROOT/templates/$PLAN_TMPL" ] || as_die "missing template: $PLAN_TMPL"
[ -f "$AS_ROOT/templates/$PROGRESS_TMPL" ] || as_die "missing template: $PROGRESS_TMPL"
[ -f "$AS_ROOT/templates/$REPORT_TMPL" ] || as_die "missing template: $REPORT_TMPL"

as_lock
if [ -n "$CLAIM_ARG" ]; then
  CLAIM_ID="$(as_norm_id "$CLAIM_ARG")"
  if compgen -G "$AS_ROOT/plan/todo/$CLAIM_ID-*" >/dev/null \
    || compgen -G "$AS_ROOT/plan/done/$CLAIM_ID-*" >/dev/null \
    || grep -q "^| *$CLAIM_ID *|" "$AS_ROOT/plan/index.md" 2>/dev/null \
    || grep -q "^| *$CLAIM_ID *|" "$AS_ROOT/plan.md" 2>/dev/null; then
    as_die "plan:$CLAIM_ID already exists — a claimed id must be free"
  fi
fi

if [ -n "$CLAIM_ARG" ]; then ID="$CLAIM_ID"; else ID="$(as_next_plan_id)"; fi
DATE="$(as_today)"
CELL="$(as_cell "$TITLE")"
PKG_REL="plan/todo/${ID}-${SLUG}"
PKG="$AS_ROOT/$PKG_REL"
PKG_TMP="$AS_TMPDIR/${ID}-${SLUG}"
mkdir -p "$PKG_TMP/content"
: > "$PKG_TMP/runs.jsonl"
PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/$PLAN_TMPL" "$PKG_TMP/plan.md"
PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/$PROGRESS_TMPL" "$PKG_TMP/progress.md"
PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/plan-content-index.md" "$PKG_TMP/content_index.md"
if [ "$KIND" = "exp-plan" ]; then
  PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
    as_fill_template "$AS_ROOT/templates/$REPORT_TMPL" "$PKG_TMP/report.md"
fi
while IFS= read -r category; do
  [ -n "$category" ] || continue
  mkdir -p "$PKG_TMP/content/$category"
  : > "$PKG_TMP/content/$category/.gitkeep"
done < <(python3 "$TOOL" categories "$AS_ROOT")
mkdir -p "$AS_ROOT/plan/todo" "$AS_ROOT/plan/done"
mv "$PKG_TMP" "$PKG"

PLAN_LINK="$PKG_REL/plan.md"
as_insert_row "$AS_ROOT/plan.md" "$SEC_TODO" \
  "| $ID | $KIND | $CELL | todo | $DATE | [$PLAN_LINK]($PLAN_LINK) |"
IDX_LINK="$(as_index_link plan/index.md "$PLAN_LINK")"
as_insert_row_first_table "$AS_ROOT/plan/index.md" \
  "| $ID | $KIND | $CELL | todo | $DATE |  |  | - | [$IDX_LINK]($IDX_LINK) |"

echo "plan:$ID created ($KIND)$( [ -n "$CLAIM_ARG" ] && printf ' (claimed)') → $PKG_REL/"
echo "Next: fill plan.md, progress.md and content_index.md; run start-plan.sh $ID after the contract is ready."
as_commit_transition "plan: open $ID" plan.md plan/index.md "$PKG_REL"
