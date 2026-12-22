#!/usr/bin/env bash
# t61: v2.0.1 P0 fixes — fresh exp-plan starts without fabricated round/verification
# rows, OS junk in content/ does not fail registration, empty tables are still
# rejected when completing as done, revise-plan refuses drafts/done packages and
# rolls back invalid revisions, and normalize-index works on v2 assets without
# the legacy fix-plan-index.sh helper.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SB="$(build_sandbox t61)"
WS="$SB/AGENTSPACE"

# --- 1. fresh exp-plan template starts cleanly -------------------------------
OUT="$(bash "$WS/scripts/new-plan.sh" "fresh exp template" --kind exp)"
ID="$(printf '%s' "$OUT" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
PKG="$(find "$WS/plan" -mindepth 1 -maxdepth 1 -type d -name "$ID-*" -print -quit)"
[ -n "$PKG" ] || fail "exp package missing for $ID"

python3 - "$PKG/plan.md" <<'PY'
import re
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()


def fill_section(src, heading, body):
    pattern = rf"(## {re.escape(heading)}\n\n).*?(\n\n## |\Z)"
    return re.sub(pattern, lambda m: m.group(1) + body + m.group(2), src, flags=re.S)


for name, body in {
    "Goal": "Measure treatment latency against baseline.",
    "Context": "Known baseline from plan context.",
    "Constraints": "Fixed hardware and fixed budget.",
    "Question": "Does treatment lower p95 latency?",
    "Experiment design": "Compare baseline and treatment with identical config.",
    "Budget and stop conditions": "At most 5 rounds or 30 minutes.",
    "References": "- None.",
}.items():
    text = fill_section(text, name, body)
text = fill_section(text, "Scope", "### In scope\n\n- Latency measurement\n\n### Out of scope\n\n- None.")
text = re.sub(r"(\| ID \| Hypothesis \| Falsification \|\n\| --- \| --- \| --- \|)",
              r"\1\n| H1 | Treatment lowers latency | p95 delta <= 0 |", text)
text = re.sub(r"(\| Outcome \| Criterion \| Action \|\n\| --- \| --- \| --- \|)",
              r"\1\n| Supported | p95 drop > 5% | Adopt |", text)
text = re.sub(r"(\| ID \| Criterion \| Verification \|\n\| --- \| --- \| --- \|)",
              r"\1\n| AC-1 | Latency measured | Report and round evidence |", text)
open(path, "w", encoding="utf-8").write(text)
PY

python3 - "$PKG/progress.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read().replace("- Not started.", "- Previous status todo; ready to run.")
open(p, "w", encoding="utf-8").write(s)
PY
touch "$PKG/content/config/.DS_Store"
assert_ok bash "$WS/scripts/start-plan.sh" "$ID"
grep -qx 'status: active' "$PKG/progress.md" || fail "progress.md status not active after start"
[ ! -e "$PKG/revisions.md" ] || fail "unexpected revisions.md"

# Empty rounds/verification are allowed before execution, never at done completion.
assert_fails bash "$WS/scripts/complete-plan.sh" "$ID" done "premature close"

# --- 2. revise-plan refuses invalid revisions and restores original ---------
printf '%s\n' '   ' > "$SB/empty-section.md"
cp "$PKG/plan.md" "$SB/plan.before.md"
assert_fails bash "$WS/scripts/revise-plan.sh" "$ID" --section Goal --instruction "Empty goal" --content-file "$SB/empty-section.md"
cmp -s "$PKG/plan.md" "$SB/plan.before.md" || fail "failed revision did not restore original plan.md"
[ ! -e "$PKG/revisions.md" ] || fail "failed revision appended revisions.md"

# Draft plans are edited directly, never through revise-plan.
DRAFT_OUT="$(bash "$WS/scripts/new-plan.sh" "draft contract" --kind dev)"
DRAFT_ID="$(printf '%s' "$DRAFT_OUT" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
assert_fails bash "$WS/scripts/revise-plan.sh" "$DRAFT_ID" --section Goal --instruction "Draft edit" --content-file "$ROOT/README.md"

# Complete this plan properly, then confirm done contracts are immutable.
make_plan_ready "$WS" "completable dev plan" dev
DEV_ID="$READY_PLAN_ID"
DEV_PKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$DEV_ID" >/dev/null
python3 - "$DEV_PKG/progress.md" <<'PY'
import re
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("- [ ] T01", "- [x] T01")
s = re.sub(r"\| AC-1 \| ([^|]+) \| pending \| - \|", r"| AC-1 | \1 | pass | test output |", s)
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Done.")
open(p, "w", encoding="utf-8").write(s)
PY
bash "$WS/scripts/complete-plan.sh" "$DEV_ID" done "all tasks done" >/dev/null
assert_fails bash "$WS/scripts/revise-plan.sh" "$DEV_ID" --section Goal --instruction "Edit closed contract" --content-file "$ROOT/README.md"

# --- 3. new-plan creates flat packages directly under plan/ -----------------
assert_ok bash "$WS/scripts/new-plan.sh" "parent dir check" --kind dev
compgen -G "$WS/plan/[0-9]*-parent-dir-check/plan.md" >/dev/null || fail "flat package not created under plan/"
[ ! -d "$WS/plan/todo" ] || fail "new-plan created legacy plan/todo directory"

# --- 4. normalize-index runs on v2 assets without fix-plan-index.sh ---------
[ ! -e "$WS/scripts/fix-plan-index.sh" ] || fail "fix-plan-index.sh unexpectedly present"
git -C "$WS" tag pre-update-v2.0.1-test
OUT="$(bash "$ROOT/skills/agentspace-update/scripts/update-assets.sh" "$SB" normalize-index 2>&1)" \
  || fail "normalize-index failed on v2 workspace: $OUT"

echo "PASS t61"
