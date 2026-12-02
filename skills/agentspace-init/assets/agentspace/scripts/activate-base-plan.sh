#!/usr/bin/env bash
# Activate a base plan: pending review → active, pin the file's sha256 (12 hex) into the
# plan/index.md Base row. From this point the file is immutable — no script
# ever writes it again and doctor [17] reports any checksum drift.
# Usage: activate-base-plan.sh <id>
#   Runs ONLY after the user explicitly approved the reviewed file (the
#   review flow itself lives in the agentspace-base-plan skill / AGENTS.md:
#   draft written → session ended → user comments on the file → approval).
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ID="$(as_norm_id "${1:-}")"
KEY="base:$ID"
DATE="$(as_today)"

SRC=( "$AS_ROOT"/plan/base/"$ID"-*.md )
[ -e "${SRC[0]}" ] || as_die "$KEY not found in plan/base/"

STATE="$(as_row_cell "$AS_ROOT/plan/index.md" "$KEY" 4)"
[ "$STATE" = "pending review" ] || as_die "$KEY state is \"$STATE\" — only a pending-review base plan can be activated"

# Gate: the direction section must be filled (template placeholder gone) —
# an activated anchor is frozen, so it cannot ship as an empty skeleton.
{ grep -Fq "$BASE_PH_DIR" "${SRC[0]}" || grep -Fq "$BASE_PH_DIR_LEGACY" "${SRC[0]}"; } \
  && as_die "$KEY direction section still holds the template placeholder — fill Direction before activation"
command -v python3 >/dev/null 2>&1 || as_die "activate-base-plan.sh needs python3 (sha256 checksum)"

as_lock

HASH="$(PYTHONIOENCODING=utf-8 python3 -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest()[:12])" "${SRC[0]}")"

# plan/index.md Base row: state ($4), review date ($6), checksum ($7).
as_set_row_cells "$AS_ROOT/plan/index.md" "$KEY" "index missing $KEY" \
  "4=active" "6=$DATE" "7=$HASH"

# plan.md Base row: state ($4) — the Direction cell may carry an escaped pipe.
as_set_row_cells "$AS_ROOT/plan.md" "$KEY" "plan.md Base section missing $KEY" "4=active"

echo "$KEY → active (checksum pinned: $HASH)"
echo "The file is now immutable — any modification is reported by doctor [17]; a direction change can only be a NEW base plan superseding this one (retire-base-plan.sh $ID replaced \"reason\" --by <new-id>)"
as_commit_hint "base plan: activate $KEY" plan/index.md plan.md
