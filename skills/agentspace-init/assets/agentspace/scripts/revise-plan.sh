#!/usr/bin/env bash
# Apply a user-directed change to exactly one H2 section of an activated plan.md,
# record the instruction and hashes in revisions.md, and update the pinned hash.
# Usage: revise-plan.sh <id> --section <heading> --instruction <text> --content-file <path>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
shift || true
SECTION=""; INSTRUCTION=""; CONTENT_FILE=""; BY_RESEARCH=""; OWNER_TOKEN="${AS_RESEARCH_TOKEN:-}"; MANUAL_TAKEOVER=0
while [ $# -gt 0 ]; do
  case "$1" in
    --section) [ $# -ge 2 ] || as_die "--section needs a heading"; SECTION="$2"; shift 2 ;;
    --instruction) [ $# -ge 2 ] || as_die "--instruction needs text"; INSTRUCTION="$2"; shift 2 ;;
    --content-file) [ $# -ge 2 ] || as_die "--content-file needs a path"; CONTENT_FILE="$2"; shift 2 ;;
    --no-commit) AS_NO_COMMIT=1; shift ;;
    --by-research) [ $# -ge 2 ] || as_die "--by-research needs a value"; BY_RESEARCH="$2"; shift 2 ;;
    --owner-token) [ $# -ge 2 ] || as_die "--owner-token needs a value"; OWNER_TOKEN="$2"; shift 2 ;;
    --manual-takeover) MANUAL_TAKEOVER=1; shift ;;
    *) as_die "unknown argument: $1" ;;
  esac
done
[ -n "$SECTION" ] && [ -n "$INSTRUCTION" ] && [ -n "$CONTENT_FILE" ] \
  || as_die "Usage: revise-plan.sh <id> --section <heading> --instruction <text> --content-file <path>"
[ -f "$CONTENT_FILE" ] || as_die "content file not found: $CONTENT_FILE"

as_lock
PKG_REL="$(as_plan_pkg_rel "$ID" || true)"
[ -n "$PKG_REL" ] || as_die "plan:$ID is not a plan package under plan/ (done packages are immutable; draft plans are edited directly before start-plan.sh)"
PKG="$AS_ROOT/$PKG_REL"
OWNER_ARGS=(--by-research "$BY_RESEARCH" --owner-token "$OWNER_TOKEN")
[ "$MANUAL_TAKEOVER" -eq 1 ] && OWNER_ARGS+=(--manual-takeover)
python3 "$AS_ROOT/scripts/research_lib.py" check-owner "$ID" --op revise-plan "${OWNER_ARGS[@]}" >/dev/null \
  || as_die "plan:$ID belongs to a research-plan envelope — revise child plans only through their owning research-plan"
grep -qx 'status: active' "$PKG/progress.md" || as_die "plan:$ID is not active (progress.md status must be active); draft plans are edited directly before start-plan.sh"
EXPECTED="$(as_plan_cell "$ID" Contract)"
[ -n "$EXPECTED" ] && [ "$EXPECTED" != "-" ] || as_die "plan:$ID is not activated; edit the draft before start-plan.sh"
TOOL="$AS_ROOT/scripts/plan-check.py"
BEFORE="$(python3 "$TOOL" hash "$PKG/plan.md")"
[ "$BEFORE" = "$EXPECTED" ] || as_die "plan:$ID plan.md already differs from the pinned hash; report the drift to the user instead of revising automatically"
TMP_PLAN="$(mktemp "$AS_TMPDIR/plan.XXXXXXXX")"
python3 "$TOOL" replace-section "$PKG/plan.md" "$TMP_PLAN" "$SECTION" "$CONTENT_FILE" \
  || { rm -f "$TMP_PLAN"; as_die "could not replace section '$SECTION' in plan.md"; }
AFTER="$(python3 "$TOOL" hash "$TMP_PLAN")"
DATE="$(as_today)"
REV_TMP="$(mktemp "$AS_TMPDIR/revisions.XXXXXXXX")"
if [ -f "$PKG/revisions.md" ]; then
  cp "$PKG/revisions.md" "$REV_TMP"
else
  PH_ID="$ID" PH_DATE="$DATE" as_fill_template "$AS_ROOT/templates/plan-revisions.md" "$REV_TMP"
fi
NEXT="$(awk '/^### R[0-9]+/ { n++ } END { print n + 1 }' "$REV_TMP")"
INSTR_ONE="$(printf '%s' "$INSTRUCTION" | tr '\n\r\t' '   ')"
SECTION_ONE="$(printf '%s' "$SECTION" | tr '\n\r\t' '   ')"
printf '\n### R%s — %s — %s\n- User instruction: %s\n- Section: %s\n- Before: %s\n- After: %s\n' \
  "$NEXT" "$DATE" "$SECTION_ONE" "$INSTR_ONE" "$SECTION_ONE" "$BEFORE" "$AFTER" >> "$REV_TMP"
BACKUP_PLAN="$(mktemp "$AS_TMPDIR/plan.bak.XXXXXXXX")"
cp "$PKG/plan.md" "$BACKUP_PLAN"
HAD_REV=0
BACKUP_REV="$AS_TMPDIR/revisions.bak"
if [ -f "$PKG/revisions.md" ]; then
  HAD_REV=1
  BACKUP_REV="$(mktemp "$AS_TMPDIR/revisions.bak.XXXXXXXX")"
  cp "$PKG/revisions.md" "$BACKUP_REV"
fi
mv "$TMP_PLAN" "$PKG/plan.md"
mv "$REV_TMP" "$PKG/revisions.md"
if ! CHECK="$(python3 "$TOOL" validate "$AS_ROOT" "$PKG" --phase ready 2>&1)"; then
  mv "$BACKUP_PLAN" "$PKG/plan.md"
  if [ "$HAD_REV" -eq 1 ]; then mv "$BACKUP_REV" "$PKG/revisions.md"; else rm -f "$PKG/revisions.md"; fi
  printf '%s\n' "$CHECK" >&2
  as_die "revision of '$SECTION' failed validation; original files restored"
fi
rm -f "$BACKUP_PLAN"
[ "$HAD_REV" -eq 0 ] || rm -f "$BACKUP_REV"
as_plan_set "$ID" Contract="$AFTER"

echo "plan:$ID revised section '$SECTION': ${BEFORE:0:12} → ${AFTER:0:12}"
as_commit_transition "plan: revise $ID" plan/index.md "${PKG#$AS_ROOT/}/plan.md" "${PKG#$AS_ROOT/}/revisions.md"
