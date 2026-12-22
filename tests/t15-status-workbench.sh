#!/usr/bin/env bash
# t15: status workbench — strict template sections (4-part Recent activity: mainline soft slot /
# host commits / workspace events / ledger), soft-alert negatives (malformed row /
# version drift / uncommitted), escape-aware Progress overview with a raw-pipe title,
# host-commit stream with iteration linkage + Last closed anchor, empty states,
# and per-part caps (events 10 / ledger 5).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t15)"
WS="$SB/AGENTSPACE"
ST="$WS/scripts/status.sh"
WSV="$(grep -o '"version": "[^"]*"' "$WS/.agentspace-version.json" | head -1 | cut -d'"' -f4)"
[ -n "$WSV" ] || fail "workspace version unreadable"

# --- 0) empty state: no git and no events -> each of the three sections shows its placeholder ---
SB_NG="$(mktemp -d /tmp/as-t15-nogit-XXXXXX)"
cp -R "$WS" "$SB_NG/ws"
rm -rf "$SB_NG/ws/.git"
OUT_NG="$(bash "$SB_NG/ws/scripts/status.sh" "$WSV")"
assert_output_contains "$OUT_NG" "(no host repo)"
assert_output_contains "$OUT_NG" "(no activity)"
assert_output_contains "$OUT_NG" "(no ledger entries)"
rm -rf "$SB_NG"

mc() { git -C "$WS" add -A >/dev/null 2>&1; git -C "$WS" commit -qm "test: t15 milestone" >/dev/null 2>&1 || true; }
hc() { git -C "$SB" add -A >/dev/null 2>&1; git -C "$SB" -c user.name=test -c user.email=test@test commit -qm "$1" >/dev/null 2>&1 || true; }

# --- 1) strict template: literal headings + soft-slot placeholders + sections + all-green baseline ---
OUT="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT" "# AGENTSPACE Status "
assert_output_contains "$OUT" "## Project overview"
assert_output_contains "$OUT" "- Project: —"
assert_output_contains "$OUT" "## Version and environment"
assert_output_contains "$OUT" "✓ match"
assert_output_contains "$OUT" "## Progress overview"
assert_output_contains "$OUT" "## In progress"
assert_output_contains "$OUT" "## Recent activity"
assert_output_contains "$OUT" "### Mainline"
assert_output_contains "$OUT" "- Recent mainline: —"
assert_output_contains "$OUT" "### Code commits (host repo · last 5)"
assert_output_contains "$OUT" "### Workspace events (last 10)"
assert_output_contains "$OUT" "### Ledger (agentspace bookkeeping · last 5)"
assert_output_contains "$OUT" "## Soft alerts (0)"
assert_output_contains "$OUT" "✓ no soft alerts"
assert_output_contains "$OUT" "## Session entry"
assert_output_contains "$OUT" "✓ no closed iterations"
assert_output_contains "$OUT" "✓ empty"
assert_output_contains "$OUT" "✓ none in progress"
assert_output_contains "$OUT" "- $(date +%F)"     # ledger line carries the date
# host stream: the host init commit is listed; the Summary placeholder must keep its exact shape (sha is hex)
assert_output_contains "$OUT" "· init"
printf '%s\n' "$OUT" | grep -Eq '^  Summary\[[0-9a-f]+\]: —$' || fail "Summary placeholder missing or malformed"

# --- 1b) section order: the 7 fixed ## sections appear in order (### subsections do not interfere) ---
ORDER_ERR="$(printf '%s\n' "$OUT" | awk '
  BEGIN { split("Project overview|Version and environment|Progress overview|In progress|Recent activity|Soft alerts|Session entry", want, "|") }
  /^## / {
    h=$0; sub(/^## +/, "", h); sub(/[(].*/, "", h); gsub(/ +$/, "", h)
    i++
    if (h != want[i]) { print "got \"" h "\" at #" i ", want \"" want[i] "\""; exit 1 }
  }
  END { if (i != 7) { print "found " i " sections, want 7"; exit 1 } }
')" || fail "status section order mismatch: $ORDER_ERR"

# --- 1c) Recent activity UTF-8 regression: ledger line "- " 2 bytes + date prefix 11 + "commit: " 8
# -> 38 x fill to byte 59, the 4-byte emoji starts at byte 60, head -c 60 cuts inside the emoji
# first byte -> the stripped output must still be valid UTF-8 ---
git -C "$WS" commit -q --allow-empty -m "$(printf 'x%.0s' {1..38})😀"
OUT_UTF8="$(bash "$ST" "$WSV")"
if ! printf '%s' "$OUT_UTF8" | python3 -c "import sys; sys.stdin.buffer.read().decode('utf-8')" >/dev/null 2>&1; then
  fail "status output is not valid UTF-8 (60-byte trunc cut inside a 4-byte char)"
fi

# --- 2) soft-alert negative: version drift ---
OUT2="$(bash "$ST" 9.9.9)"
assert_output_contains "$OUT2" "⚠ drift (plugin v9.9.9)"
assert_output_contains "$OUT2" "⚠ version: workspace v$WSV != plugin v9.9.9"

# --- 3) soft-alert negative: shape (bad row) + uncommitted ---
printf '| 主题 | 只有三格 |\n' >> "$WS/notes.md"
OUT3="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT3" "⚠ shape:"
# with alerts present the Soft alerts section must not print one empty line per file (display bug found in real testing)
ALERT_SEC3="$(printf '%s\n' "$OUT3" | awk '/^## Soft alerts/{f=1;next} /^## /{f=0} f')"
[ "$(printf '%s\n' "$ALERT_SEC3" | grep -c '^$' || true)" -le 1 ] || fail "soft-alert section has stray blank lines"
grep -vF '| 主题 | 只有三格 |' "$WS/notes.md" > "$WS/notes.md.tmp" && mv "$WS/notes.md.tmp" "$WS/notes.md"
printf 'scratch\n' > "$WS/scratch.txt"
OUT4="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT4" "⚠ git: "
rm -f "$WS/scratch.txt"
OUT5="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT5" "✓ no soft alerts"       # everything restored -> back to all-green

# --- 4) \| regression: a raw-pipe title through the whole chain ---
make_plan_ready "$WS" "esc pipe plan" dev
PLAN="$READY_PLAN_ID"
PLAN_PKG="$READY_PLAN_PKG"
bash "$WS/scripts/start-plan.sh" "$PLAN" >/dev/null
mc
bash "$WS/scripts/new-iteration.sh" "$PLAN" "list | 修复 + close diff" >/dev/null 2>&1
ITER="$(ls -d "$WS"/iterations/iteration_[0-9]* | sort | tail -1 | xargs basename | sed 's/iteration_//')"
# transition scripts auto-commit their paths; record an agent progress update so the
# manual milestone below is a real non-empty commit for the Ledger stream check.
printf '\n- %s t15 agent milestone note\n' "$(date +%F)" >> "$PLAN_PKG/progress.md"
mc
# host-side commit — close records the host end commit -> linkage lookup + Last closed anchor
printf 'host = 1\n' > "$SB/host.py"
hc "feat: host side change"
# In progress view: the escaped-pipe title shows intact
OUT_MID="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT_MID" "list \\| 修复 + close diff"
# Recent activity: workspace events (index date columns, no commit needed) + ledger summaries (type-prefix mapping)
assert_output_contains "$OUT_MID" "$(date +%F) plan created: esc pipe plan"
assert_output_contains "$OUT_MID" "$(date +%F) iteration opened: list \\| 修复 + close diff"
assert_output_contains "$OUT_MID" "$(date +%F) test: t15 milestone"  # 台账(test:→测试)
# host commit block: the feat commit is listed
assert_output_contains "$OUT_MID" "feat: host side change"
# close: fill the Result section -> close (the result carries a raw pipe) -> the index row must stay intact (8 columns + 2 escaped pipes)
python3 - "$WS/iterations/iteration_$ITER/readme.md" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("<!-- metrics / conclusion; required before closing the iteration -->", "指标: a | b (raw pipes stay section-local)")
open(p, "w").write(s)
PYEOF
assert_ok bash "$WS/scripts/close-iteration.sh" "$ITER" "esc | result"
LINE="$(grep -F "| $ITER |" "$WS/iterations/index.md")"
[ -n "$LINE" ] || fail "index row for iteration_$ITER missing"
NF="$(printf '%s\n' "$LINE" | awk -F'|' '{print NF}')"
[ "$NF" = "12" ] || fail "index row $ITER has $NF fields (expect 12 = 8 cols + 2 escaped pipes): $LINE"
assert_contains "$WS/iterations/index.md" "list \\| 修复 + close diff"
assert_contains "$WS/iterations/index.md" "esc \\| result"
assert_contains "$WS/iterations.md" "list \\| 修复 + close diff"
mc
# Progress overview: escape-aware counts; a closed iteration is not In progress (assert inside that section —
# the Recent activity iteration-closed line legitimately carries the suffix; a whole-output assertion would depend on truncation)
OUT_AFTER="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT_AFTER" "1 iterations (1 closed)"
PROGRESS_SEC="$(printf '%s\n' "$OUT_AFTER" | awk '/^## In progress/{f=1;next} /^## /{f=0} f')"
assert_output_not_contains "$PROGRESS_SEC" "(iteration_$ITER)"
# Recent activity: the close event (completed date) is listed
assert_output_contains "$OUT_AFTER" "$(date +%F) iteration closed: list \\| 修复 + close diff"
# host commits: the host commit recorded at close links back to this iteration
assert_output_contains "$OUT_AFTER" "feat: host side change"
assert_output_contains "$OUT_AFTER" "Linked: iteration_$ITER · plan:"
# Session entry: Last closed anchor (title + close date + host SHA)
assert_output_contains "$OUT_AFTER" "- Last closed: iteration_$ITER — list \\| 修复 + close diff ("
assert_output_contains "$OUT_AFTER" "closed · host "
# status output must not leak raw \037 shielding bytes (escaped pipes are restored to \| on display)
ESC_BYTE="$(printf '\037')"
if printf '%s' "$OUT_MID" | grep -Fq "$ESC_BYTE" || printf '%s' "$OUT_AFTER" | grep -Fq "$ESC_BYTE"; then
  fail "status output leaks raw ESC byte"
fi
# Recent activity: completed-state branch — the failed label (drop the Result placeholder first for the complete-plan gate)
python3 - "$PLAN_PKG/progress.md" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
p.write_text(p.read_text().replace("## Outcome\n\n- Pending.", "## Outcome\n\n- cap result"))
PY
bash "$WS/scripts/complete-plan.sh" "$PLAN" failed "cap result" >/dev/null 2>&1
mc
OUT_FAIL="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT_FAIL" "$(date +%F) plan failed: esc pipe plan"

# --- 5) Recent activity: note-added + handoff-produced event stream ---
printf '| cap probe note | 标签 | 结论 | plan:%s | %s | [notes/cap-probe-note.md](notes/cap-probe-note.md) |\n' "$PLAN" "$(date +%F)" >> "$WS/notes.md"
printf '# cap probe note\n\n> Created: %s\n> Source: plan:%s\n\n## Conclusion\n\ncap probe note body.\n' "$(date +%F)" "$PLAN" > "$WS/notes/cap-probe-note.md"
bash "$WS/scripts/handoff.sh" --produce --name cap-probe --description "cap probe" >/dev/null 2>&1
mc
OUT5="$(bash "$ST" "$WSV")"
assert_output_contains "$OUT5" "$(date +%F) note added: cap probe note"
assert_output_contains "$OUT5" "$(date +%F) handoff produced: cap-probe"

# --- 6) section caps: 10 events / 5 ledger lines (same-day overflow keeps the truly newest) ---
for n in {1..13}; do
  git -C "$WS" commit -q --allow-empty -m "feat: cap probe $n"
done
OUT_CAP="$(bash "$ST" "$WSV")"
EVENT_SEC="$(printf '%s\n' "$OUT_CAP" | awk '/^### Workspace events/{f=1;next} /^### /{f=0} /^## /{f=0} f')"
CNT_E="$(printf '%s\n' "$EVENT_SEC" | grep -c '^- ' || true)"
# same-day closure suppresses created/opened (plan-failed / iteration-closed stand for it) -> 4 lines: failed/closed/note/handoff
[ "$CNT_E" = "4" ] || fail "Workspace events shows $CNT_E lines (expect 4: plan failed / iteration closed / note / handoff)"
LEDGER_SEC="$(printf '%s\n' "$OUT_CAP" | awk '/^### Ledger/{f=1;next} /^### /{f=0} /^## /{f=0} f')"
CNT_L="$(printf '%s\n' "$LEDGER_SEC" | grep -c '^- ' || true)"
[ "$CNT_L" = "5" ] || fail "Ledger shows $CNT_L lines (expect 5 cap)"
assert_output_contains "$OUT_CAP" "$(date +%F) feature: cap probe 13"

# --- 6b) event 10-cap boundary: >10 same-day events -> exactly 10 lines, newest included ---
# notes stream semantics = header insertion (newest first) -> reverse append is equivalent (12 is newest, file order first)
for n in {12..1}; do
  fn="cap-event-$(printf '%02d' "$n").md"
  printf '| cap event %02d | 标签 | 结论 | plan:%s | %s | [notes/%s](notes/%s) |\n' "$n" "$PLAN" "$(date +%F)" "$fn" "$fn" >> "$WS/notes.md"
  printf '# cap event %02d\n\n> Created: %s\n> Source: plan:%s\n\n## Conclusion\n\ncap event body.\n' "$n" "$(date +%F)" "$PLAN" > "$WS/notes/$fn"
done
mc
OUT_EV="$(bash "$ST" "$WSV")"
EVENT_SEC2="$(printf '%s\n' "$OUT_EV" | awk '/^### Workspace events/{f=1;next} /^### /{f=0} /^## /{f=0} f')"
CNT_E2="$(printf '%s\n' "$EVENT_SEC2" | grep -c '^- ' || true)"
[ "$CNT_E2" = "10" ] || fail "Workspace events shows $CNT_E2 lines (expect 10 cap)"
assert_output_contains "$OUT_EV" "$(date +%F) note added: cap event 12"
assert_ok bash "$WS/scripts/doctor.sh"

rm -rf "$SB"
echo "PASS t15"
