#!/usr/bin/env bash
# t64: single daily status surface (progress.md) + lightweight iteration anchor,
# unified run-artifact home under plan content/runs/, transition script atomic
# ledger auto-commit with --no-commit / env opt-outs and path isolation, and
# as_slug_of trailing-hyphen stripping at the 40-char cut.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t64)"
WS="$SB/AGENTSPACE"

# --- 1. as_slug_of never leaves a hyphen at the 40-char cut -------------------
TAIL_TITLE="$(python3 -c 'print("a" * 39 + " tail")')"
BEFORE_HEAD="$(git -C "$WS" rev-parse HEAD)"
OUT="$(bash "$WS/scripts/new-plan.sh" "$TAIL_TITLE" --no-commit 2>&1)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
assert_output_contains "$OUT" "add -A --"
[ "$(git -C "$WS" rev-parse HEAD)" = "$BEFORE_HEAD" ] || fail "--no-commit advanced ledger HEAD"
PKG="$(find "$WS/plan/todo" -mindepth 1 -maxdepth 1 -type d -name '*-aaaa*' -print -quit)"
[ -n "$PKG" ] || fail "package dir not created"
BASE="$(basename "$PKG")"
case "$BASE" in *-) fail "slug ends with a hyphen: $BASE" ;; esac
SLUG_PART="${BASE#*-}"
[ "${#SLUG_PART}" -eq 39 ] || fail "expected 39-char stripped slug, got ${#SLUG_PART}: $BASE"
PID="$(sed -n 's/^id: //p' "$PKG/plan.md" | head -1)"

# env opt-out also skips auto-commit and prints the fallback command
fill_plan_package "$PKG" "$PID" "$TAIL_TITLE" dev
OUT="$(AGENTSPACE_NO_AUTO_COMMIT=1 bash "$WS/scripts/start-plan.sh" "$PID" 2>&1)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
[ -n "$(git -C "$WS" status --porcelain)" ] || fail "AGENTSPACE_NO_AUTO_COMMIT=1 left nothing uncommitted"
git -C "$WS" add -A
git -C "$WS" commit -qm "test: baseline active plan"

# --- 2. auto-commit isolates its own paths from staged/unstaged agent edits ---
printf '\n<!-- agent env edit in progress -->\n' >> "$WS/env.md"
git -C "$WS" add env.md
OUT="$(bash "$WS/scripts/add-plan-doc.sh" "$PID" design 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: add design to $PID" ] || fail "unexpected HEAD subject after add-plan-doc"
git -C "$WS" show --pretty=format: --name-only HEAD | grep -qx 'env.md' && fail "auto-commit swept pre-staged env.md" || true
git -C "$WS" status --porcelain -- env.md | grep -q '^M  env.md' || fail "env.md staged change was not preserved"
git -C "$WS" commit -qm "test: agent env note" -- env.md

# revise-plan auto-commits plan.md + revisions.md + index without touching env.md
printf 'Revised context for t64 with bounded scope.\n' > "$SB/ctx.txt"
OUT="$(bash "$WS/scripts/revise-plan.sh" "$PID" --section Context --instruction "t64 context wording" --content-file "$SB/ctx.txt" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: revise $PID" ] || fail "revise-plan subject mismatch"
[ -z "$(git -C "$WS" status --porcelain)" ] || fail "ledger dirty after revise-plan: $(git -C "$WS" status --porcelain)"

# --- 3. iteration readme is a code anchor; run home is plan content/runs ------
grep -q '^## Goal$' "$WS/templates/iteration-readme.md" || fail "template missing Goal"
grep -q '^## Code changes$' "$WS/templates/iteration-readme.md" || fail "template missing Code changes"
assert_not_contains "$WS/templates/iteration-readme.md" "## Run log"
assert_not_contains "$WS/templates/iteration-readme.md" "## Current state · next steps"
assert_not_contains "$WS/templates/iteration-readme.md" "## Data artifacts"

OUT="$(bash "$WS/scripts/new-iteration.sh" "$PID" "anchor step" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
README="$WS/iterations/iteration_$IID/readme.md"
[ ! -e "$WS/iterations/iteration_$IID/data" ] || fail "new-iteration created legacy data dir"
assert_not_contains "$README" "## Run log"
assert_contains "$PKG/progress.md" "iteration_$IID"

mkdir -p "$PKG/content/runs/r1"
printf 'metric=1\n' > "$PKG/content/runs/r1/out.log"
git -C "$WS" check-ignore -q "$PKG/content/runs/r1/out.log" || fail "content/runs artifact not gitignored"
[ -z "$(git -C "$WS" status --porcelain)" ] || fail "gitignored run artifact showed as dirty"
python3 - "$PKG/content_index.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
row = "| content/runs/r1/ | Run r1 outputs | test run | agent | local | active |\n"
marker = "## Entries\n"
assert marker in s
head, tail = s.split(marker, 1)
sep_end = tail.index("| --- | --- | --- | --- | --- | --- |") + len("| --- | --- | --- | --- | --- | --- |")
s = head + marker + tail[:sep_end] + "\n" + row + tail[sep_end:]
p.write_text(s)
EOF

START="$(grep '^> host start commit: ' "$README" | head -1 | sed 's/^> host start commit: //')"
printf 'code marker for t64 diff replay\n' >> "$SB/host_module.py"
git -C "$SB" add host_module.py
git -C "$SB" -c user.name=test -c user.email=test@test commit -qm "test: host code change"
END="$(git -C "$SB" rev-parse --short HEAD)"

python3 - "$README" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read().replace("<!-- metrics / conclusion; required before closing the iteration -->", "anchor verified")
open(p, "w").write(s)
PYEOF
OUT="$(bash "$WS/scripts/close-iteration.sh" "$IID" "anchor done" 2>&1)"
assert_output_contains "$OUT" "progress.md updated"
[ ! -e "$WS/iterations/iteration_$IID/data" ] || fail "close-iteration wrote gitignored data patch dir"
assert_contains "$README" "> host end commit: $END"
assert_contains "$PKG/progress.md" "closed: anchor done"
DIFF_TXT="$(git -C "$SB" diff "$START".."$END")"
assert_output_contains "$DIFF_TXT" "code marker for t64 diff replay"
git -C "$WS" show --pretty=format: --name-only HEAD | grep -q 'progress.md' || fail "close commit omitted progress.md"

# revise-iteration after close also auto-commits
OUT="$(bash "$WS/scripts/revise-iteration.sh" "$IID" --result "anchor done revised" --evidence "t64 check" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "iteration: revise $IID" ] || fail "revise-iteration did not auto-commit"

# --- 4. optional-module enable/disable and complete-plan leave a clean tree ---
OUT="$(bash "$WS/scripts/optional-module.sh" enable data 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
git -C "$WS" show --pretty=format: --name-only HEAD | grep -qx 'data.md' || fail "enable data did not commit data.md"
OUT="$(bash "$WS/scripts/optional-module.sh" disable data 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ -z "$(git -C "$WS" status --porcelain -- data.md data register.md)" ] || fail "disable data left module paths uncommitted"

# complete the optional design doc body so complete validation passes
python3 - "$PKG/design.md" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
import re
s = re.sub(r"(## [^\n]+\n\n)<!--.*?-->", r"\1Filled t64 design content.", s, flags=re.S)
open(p, "w").write(s)
PYEOF
git -C "$WS" add -A && git -C "$WS" commit -qm "test: design doc fill"
python3 - "$PKG/progress.md" <<'EOF'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | t64 output |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- t64 completed")
p.write_text(s)
EOF
OUT="$(bash "$WS/scripts/complete-plan.sh" "$PID" done "v2.1.1 flow complete" 2>&1)"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "plan: complete $PID" ] || fail "complete-plan subject mismatch"
[ -z "$(git -C "$WS" status --porcelain)" ] || fail "complete-plan left uncommitted move paths: $(git -C "$WS" status --porcelain)"
compgen -G "$WS/plan/done/$PID-*" >/dev/null || fail "done package missing after completion"
assert_ok bash "$WS/scripts/doctor.sh"

# --- 5. ledger without its own .git never commits into the parent host repo ---
SB2="$(build_sandbox t64-orphan)"
WS2="$SB2/AGENTSPACE"
rm -rf "$WS2/.git"
HOST_HEAD="$(git -C "$SB2" rev-parse HEAD)"
OUT="$(bash "$WS2/scripts/new-plan.sh" "orphan ledger probe" --no-commit 2>&1)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
OUT="$(bash "$WS2/scripts/new-plan.sh" "orphan ledger auto" 2>&1)"
assert_output_contains "$OUT" "Next [MUST]: ledger-commit now"
[ "$(git -C "$SB2" rev-parse HEAD)" = "$HOST_HEAD" ] || fail "ledger script without .git committed into parent host repo"

rm -rf "$SB" "$SB2"
echo "PASS t64"
