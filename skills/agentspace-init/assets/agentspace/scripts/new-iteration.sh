#!/usr/bin/env bash
# Create a new iteration: allocate global index, create iteration_NNNN/readme.md,
# flip latest symlink, insert a row in the iterations.md In progress table, append to iterations/index.md,
# and append a reference to the parent plan package's progress.md "Related iterations" section.
# Each iteration belongs to exactly one plan (plan-id required).
# Usage: new-iteration.sh <plan-id> "iteration content"
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
BY_RESEARCH=""; OWNER_TOKEN="${AS_RESEARCH_TOKEN:-}"; MANUAL_TAKEOVER=0
for _a in "$@"; do
  case "$_a" in
    --no-commit) AS_NO_COMMIT=1 ;;
    --manual-takeover) MANUAL_TAKEOVER=1 ;;
    *) AS_STRIP_ARGS+=("$_a") ;;
  esac
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

# extract optional --by-research / --owner-token before positional args
POS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --by-research) [ $# -ge 2 ] || as_die "--by-research needs a value"; BY_RESEARCH="$2"; shift 2 ;;
    --owner-token) [ $# -ge 2 ] || as_die "--owner-token needs a value"; OWNER_TOKEN="$2"; shift 2 ;;
    *) POS+=("$1"); shift ;;
  esac
done
set -- ${POS[@]+"${POS[@]}"}
PLAN_ARG="${1:-}"
TITLE="${2:-}"
[ -n "$PLAN_ARG" ] && [ -n "$TITLE" ] || as_die "Usage: new-iteration.sh <plan-id> \"iteration content\""

# Light-workspace guard (lib.sh): iterations is a full-workspace module —
# refuse before any read, lock or mutation.
as_require_module iterations.md iterations

# Lock BEFORE any workspace-state read (t21): the plan-todo glob and the id
# allocation must sit in the same critical section as the writes — computing
# the id pre-lock let every concurrent creator read the same "next id" and
# collide on the same iteration_NNNN.
as_lock

PLAN_ID="$(as_norm_id "$PLAN_ARG")"
PKG_REL="$(as_plan_pkg_rel "$PLAN_ID" || true)"
[ -n "$PKG_REL" ] || as_die "plan:$PLAN_ID does not exist under plan/ (iteration must belong to an active plan)"
PLAN_PKG="$AS_ROOT/$PKG_REL"
grep -qx 'status: active' "$PLAN_PKG/progress.md" \
  || as_die "plan:$PLAN_ID is not active — run start-plan.sh $PLAN_ID before opening an iteration"
if grep -qx 'kind: research-plan' "$PLAN_PKG/plan.md"; then
  as_die "plan:$PLAN_ID is a research-plan — it orchestrates child plans and does not own direct code iterations; create a child dev-plan or exp-plan instead"
fi
OWNER_ARGS=(--by-research "$BY_RESEARCH" --owner-token "$OWNER_TOKEN")
[ "$MANUAL_TAKEOVER" -eq 1 ] && OWNER_ARGS+=(--manual-takeover)
python3 "$AS_ROOT/scripts/research_lib.py" check-owner "$PLAN_ID" --op new-iteration "${OWNER_ARGS[@]}" >/dev/null \
  || as_die "plan:$PLAN_ID is managed by a research-plan envelope — create iterations only through its owning loop"

ID="$(as_next_iteration_id)"
DATE="$(as_today)"
CELL="$(as_cell "$TITLE")"
DIR="iterations/iteration_$ID"

mkdir -p "$AS_ROOT/$DIR"
PH_ID="$ID" PH_PLAN_ID="$PLAN_ID" PH_TITLE="$TITLE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/iteration-readme.md" "$AS_ROOT/$DIR/readme.md"

# latest symlink points to the newest iteration
ln -sfn "iteration_$ID" "$AS_ROOT/iterations/latest"

# Record the host start commit in the readme Environment section.
# Guarded: host must be a git repo, section must exist, line must not already be present.
HOST_HEAD="$(as_host_head)"
if [ -n "$HOST_HEAD" ] && grep -q '^## Environment$' "$AS_ROOT/$DIR/readme.md" \
   && ! grep -q '^> host start commit: ' "$AS_ROOT/$DIR/readme.md"; then
  as_insert_after "$AS_ROOT/$DIR/readme.md" "## Environment" "> host start commit: $HOST_HEAD"
fi

as_insert_row "$AS_ROOT/iterations.md" "$SEC_PROGRESS" \
  "| $ID | plan:$PLAN_ID | $CELL | $DATE | [$DIR/readme.md]($DIR/readme.md) |"

# Index append via tmp+mv: atomic (audit R8) — same rationale as new-plan.sh.
# The link is relative to iterations/index.md.
IDX_LINK="$(as_index_link iterations/index.md "$DIR/readme.md")"
tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
{ cat "$AS_ROOT/iterations/index.md" 2>/dev/null || true; echo "| $ID | plan:$PLAN_ID | $CELL | in progress | $DATE |  |  | [$IDX_LINK]($IDX_LINK) |"; } > "$tmp" \
  && as_atomic_write "$AS_ROOT/iterations/index.md" "$tmp"

# Append to the mutable progress document without touching the pinned contract.
ENTRY="- [iteration_$ID](../../iterations/iteration_$ID/readme.md) — $CELL ($DATE)"
python3 - "$PLAN_PKG/progress.md" "$SEC_RELATED" <<'PY'
import re
import sys
from pathlib import Path
path = Path(sys.argv[1])
heading = sys.argv[2]
text = path.read_text()
pattern = re.compile(r"(^## " + re.escape(heading) + r"\n\n)- None\.\n", re.M)
updated, count = pattern.subn(r"\1", text, count=1)
if count:
    path.write_text(updated)
PY
as_append_to_section "$PLAN_PKG/progress.md" "$SEC_RELATED" "$ENTRY"
echo "appended Related iterations → $PLAN_PKG/progress.md"

echo "iteration_$ID created (plan:$PLAN_ID) → $DIR/"
echo "Next: fill Goal and Code changes in $DIR/readme.md; keep daily state in ${PLAN_PKG#$AS_ROOT/}/progress.md; run artifacts go in ${PLAN_PKG#$AS_ROOT/}/content/runs/r<N>/"
as_commit_transition "iteration: open $ID (plan:$PLAN_ID)" iterations.md iterations/index.md "$DIR" "${PLAN_PKG#$AS_ROOT/}/progress.md"
