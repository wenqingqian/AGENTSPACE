#!/usr/bin/env bash
# Close an active plan package in place (no directory move): validate completion,
# update progress.md status, update plan/index.md Status/Result and rebuild plan.md.
# Usage: complete-plan.sh <id> <done|failed|abandoned> "result" [owner flags] [--no-commit]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

POS_ARGS=()
BY_RESEARCH=""; OWNER_TOKEN="${AS_RESEARCH_TOKEN:-}"; MANUAL_TAKEOVER=0
while [ $# -gt 0 ]; do
  case "$1" in
    --no-commit) AS_NO_COMMIT=1; shift ;;
    --by-research) [ $# -ge 2 ] || as_die "--by-research needs a value"; BY_RESEARCH="$2"; shift 2 ;;
    --owner-token) [ $# -ge 2 ] || as_die "--owner-token needs a value"; OWNER_TOKEN="$2"; shift 2 ;;
    --manual-takeover) MANUAL_TAKEOVER=1; shift ;;
    *) POS_ARGS+=("$1"); shift ;;
  esac
done
set -- ${POS_ARGS[@]+"${POS_ARGS[@]}"}

ID="$(as_norm_id "${1:-}")"
STATUS_ARG="${2:-}"
RESULT="${3:-}"
case "$STATUS_ARG" in
  done|failed|abandoned) ;;
  *) as_die "Usage: complete-plan.sh <id> <done|failed|abandoned> \"result\"" ;;
esac
[ -n "$RESULT" ] || as_die "Usage: complete-plan.sh <id> <done|failed|abandoned> \"result\""

OWNER_ARGS=(--by-research "$BY_RESEARCH" --owner-token "$OWNER_TOKEN")
[ "$MANUAL_TAKEOVER" -eq 1 ] && OWNER_ARGS+=(--manual-takeover)
python3 "$AS_ROOT/scripts/research_lib.py" check-owner "$ID" --op complete-plan "${OWNER_ARGS[@]}" >/dev/null \
  || as_die "plan:$ID is owned by a research-plan envelope and cannot be closed by an external call (run inside its research-plan loop with --by-research and --owner-token)"

as_lock
PKG_REL="$(as_plan_pkg_rel "$ID" || true)"
[ -n "$PKG_REL" ] || as_die "plan:$ID is not an open package under plan/"
PKG="$AS_ROOT/$PKG_REL"
if ! grep -qx 'status: active' "$PKG/progress.md"; then
  as_die "plan:$ID must be active before completion — run start-plan.sh $ID first"
fi
EXPECTED="$(as_plan_cell "$ID" Contract || true)"
[ -n "$EXPECTED" ] && [ "$EXPECTED" != "-" ] || as_die "plan:$ID has no pinned contract hash"
OPEN_ITERS="$(awk -F'|' -v sec="$SEC_PROGRESS" -v pid="plan:$ID" '
  $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ {
    p=$3; gsub(/^ +| +$/, "", p)
    if (p == pid) n++
  }
  END { print n+0 }
' "$AS_ROOT/iterations.md" 2>/dev/null || true)"
[ "${OPEN_ITERS:-0}" -eq 0 ] || as_die "plan:$ID still has $OPEN_ITERS iteration(s) in progress — close them before completing the plan"

KIND="$(as_plan_cell "$ID" Kind || true)"
if [ "$KIND" = "research-plan" ] && [ -f "$PKG/content/config/envelope.json" ]; then
  AS_LOCK_EXTERNAL=1 python3 "$AS_ROOT/scripts/as.py" envelope-stop "$ID" --code plan_closed --reason "research-plan closing" --no-commit >/dev/null || true
  python3 "$AS_ROOT/scripts/plan_index.py" render-all-children >/dev/null || true
fi

TOOL="$AS_ROOT/scripts/plan-check.py"
NOW="$(python3 "$TOOL" hash "$PKG/plan.md")"
[ "$NOW" = "$EXPECTED" ] || as_die "plan:$ID plan.md changed without an approved revision (pinned $EXPECTED, current $NOW); report to the user"
if ! CHECK="$(python3 "$TOOL" validate "$AS_ROOT" "$PKG" --phase complete --status "$STATUS_ARG" 2>&1)"; then
  printf '%s\n' "$CHECK" >&2
  as_die "plan:$ID failed completion validation"
fi

TITLE_CELL="$(as_plan_cell "$ID" Plan || true)"
DATE="$(as_today)"
RESULT_CELL="$(as_cell "$RESULT")"
RESULT_LOG="$(printf '%s' "$RESULT" | tr '\n\r\t' '   ')"
python3 "$TOOL" set-progress "$PKG/progress.md" "$STATUS_ARG" "$DATE"
as_append_to_section "$PKG/progress.md" "Log" "- $DATE closed ($STATUS_ARG): $RESULT_LOG"

python3 "$AS_ROOT/scripts/plan_index.py" set "$ID" Status="$STATUS_ARG" Completed="$DATE" Result="$RESULT_LOG"
python3 "$AS_ROOT/scripts/plan_index.py" rebuild-view >/dev/null
PARENT_ID="$(python3 "$AS_ROOT/scripts/plan_index.py" parent "$ID")"

COMMIT_PATHS=(plan.md plan/index.md "$PKG_REL")
if [ "$PARENT_ID" != "-" ] && [ -n "$PARENT_ID" ]; then
  as_plan_render_children "$PARENT_ID"
  PPKG="$(as_plan_pkg_rel "$PARENT_ID")"
  [ -z "$PPKG" ] || COMMIT_PATHS+=("$PPKG/progress.md")
fi

echo "plan:$ID $STATUS_ARG → $PKG_REL/ (status updated in plan/index.md; directory unchanged)"
if [ -f "$AS_ROOT/notes.md" ]; then
  echo "Next [SHOULD]: if the result transfers beyond this plan, write a note with source plan:$ID"
else
  echo "Note: light workspace has no notes module — run /agentspace-update to expand."
fi
as_commit_transition "plan: complete $ID" "${COMMIT_PATHS[@]}"
