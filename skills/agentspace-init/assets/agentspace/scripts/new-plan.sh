#!/usr/bin/env bash
# Create a v2 plan package in its permanent flat location plan/NNNN-slug/.
# Usage: new-plan.sh "Plan title" [--kind dev|exp|research] [--claim NNNN]
#        [--parent NNNN --by-research NNNN --owner-token TOKEN] [--no-commit]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

TITLE="${1:-}"
[ -n "$TITLE" ] || as_die "Usage: new-plan.sh \"Plan title\" [--kind dev|exp|research] [--claim NNNN] [--parent NNNN] [--no-commit]"
shift || true

KIND="dev-plan"; CLAIM_ARG=""; PARENT=""; BY_RESEARCH=""; OWNER_TOKEN="${AS_RESEARCH_TOKEN:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --kind)
      [ $# -ge 2 ] || as_die "--kind needs dev, exp or research"
      case "$2" in
        dev|dev-plan) KIND="dev-plan" ;;
        exp|exp-plan) KIND="exp-plan" ;;
        research|research-plan) KIND="research-plan" ;;
        *) as_die "--kind must be dev, exp or research: $2" ;;
      esac
      shift 2
      ;;
    --claim) [ $# -ge 2 ] || as_die "--claim needs a value"; CLAIM_ARG="$2"; shift 2 ;;
    --parent) [ $# -ge 2 ] || as_die "--parent needs a plan id"; PARENT="$2"; shift 2 ;;
    --by-research) [ $# -ge 2 ] || as_die "--by-research needs a plan id"; BY_RESEARCH="$2"; shift 2 ;;
    --owner-token) [ $# -ge 2 ] || as_die "--owner-token needs a value"; OWNER_TOKEN="$2"; shift 2 ;;
    *) as_die "unknown argument: $1 (Usage: new-plan.sh \"Plan title\" [--kind dev|exp|research] [--claim NNNN] [--parent NNNN])" ;;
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
PARENT_ID=""
if [ -n "$PARENT" ]; then
  [ "$KIND" != "research-plan" ] || as_die "a research-plan cannot be nested inside another research-plan (max depth is two levels)"
  PARENT_ID="$(as_norm_id "$PARENT")"
  export AS_RESEARCH_TOKEN="$OWNER_TOKEN"
  AS_RESEARCH_TOKEN="$OWNER_TOKEN" python3 "$AS_ROOT/scripts/research_lib.py" verify-parent "$PARENT_ID" >/dev/null \
    || as_die "parent research-plan plan:$PARENT_ID rejected the child (must be active with a running budget envelope, valid --owner-token and remaining child budget)"
fi

if [ -n "$CLAIM_ARG" ]; then
  CLAIM_ID="$(as_norm_id "$CLAIM_ARG")"
  if compgen -G "$AS_ROOT/plan/$CLAIM_ID-*" >/dev/null \
    || grep -q "^| *$CLAIM_ID *|" "$AS_ROOT/plan/index.md" 2>/dev/null; then
    as_die "plan:$CLAIM_ID already exists — a claimed id must be free"
  fi
fi

if [ -n "$CLAIM_ARG" ]; then ID="$CLAIM_ID"; else ID="$(as_next_plan_id)"; fi
DATE="$(as_today)"
CELL="$(as_cell "$TITLE")"
PKG_REL="plan/${ID}-${SLUG}"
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
if [ "$KIND" = "exp-plan" ] || [ "$KIND" = "research-plan" ]; then
  PH_ID="$ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
    as_fill_template "$AS_ROOT/templates/$REPORT_TMPL" "$PKG_TMP/report.md"
fi
while IFS= read -r category; do
  [ -n "$category" ] || continue
  mkdir -p "$PKG_TMP/content/$category"
  : > "$PKG_TMP/content/$category/.gitkeep"
done < <(python3 "$TOOL" categories "$AS_ROOT")
mkdir -p "$AS_ROOT/plan"
mv "$PKG_TMP" "$PKG"

PARENT_CELL="-"
[ -n "$PARENT_ID" ] && PARENT_CELL="$PARENT_ID"
python3 "$AS_ROOT/scripts/plan_index.py" add --id "$ID" --kind "$KIND" --title "$TITLE" --status todo --date "$DATE" --parent "$PARENT_CELL" --contract "-"

COMMIT_PATHS=(plan.md plan/index.md "$PKG_REL")
if [ -n "$PARENT_ID" ]; then
  as_plan_render_children "$PARENT_ID"
  PPKG="$(as_plan_pkg_rel "$PARENT_ID")"
  [ -z "$PPKG" ] || COMMIT_PATHS+=("$PPKG/progress.md")
fi
as_plan_rebuild_view >/dev/null

echo "plan:$ID created ($KIND)$( [ -n "$CLAIM_ARG" ] && printf ' (claimed)') → $PKG_REL/"
echo "Next: fill plan.md, progress.md and content_index.md; run start-plan.sh $ID after the contract is ready."
as_commit_transition "plan: open $ID" "${COMMIT_PATHS[@]}"
