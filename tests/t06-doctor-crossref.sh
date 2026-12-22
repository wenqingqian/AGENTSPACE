#!/usr/bin/env bash
# t06: doctor cross-reference checks — green on a consistent content-rich
# workspace; red on: iteration→plan mismatch [6], note Source malformed [7],
# note Source target missing [7], missing note back-link [8]. Each case uses a
# fresh sandbox and locks the failure reason with output assertions.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

# helper: create a note file from the template with a given Source and optional
# Details back-link text
make_note() {
  local ws="$1" slug="$2" title="$3" src="$4" backlink="$5"
  sed -e "s/{{TITLE}}/$title/g" -e "s/{{DATE}}/2026-08-04/" "$ws/templates/note.md" > "$ws/notes/$slug.md"
  python3 - "$ws/notes/$slug.md" "$src" "$backlink" <<'EOF'
import sys
p, src, backlink = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p).read()
s = s.replace("<!-- required: plan:NNNN / iteration_NNNN -->", src)
import re
s = re.sub(r"^> Status:.*$", "> Status: active", s, flags=re.M)
s = re.sub(r"^> Last verified:.*$", "> Last verified: 2026-08-04", s, flags=re.M)
s = s.replace("> Current: <!-- one-line current conclusion; only verified active notes enter notes.md -->", "> Current: " + open(p).read().splitlines()[0][2:].strip())
if backlink:
    s = s.replace("<!-- Context / data / how to reproduce -->", backlink)
open(p, "w").write(s)
EOF
}

# helper: append a notes.md entry row after the table separator
add_note_row() {
  local ws="$1" slug="$2" title="$3" src="$4"
  python3 - "$ws/notes.md" "$slug" "$title" "$src" <<'EOF'
import sys
p, slug, title, src = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
s = open(p).read()
row = f"| {title} | test | {title} | {src} | 2026-08-04 | [notes/{slug}.md](notes/{slug}.md) |"
s = s.replace("| --- | --- | --- | --- | --- | --- |",
              "| --- | --- | --- | --- | --- | --- |\n" + row, 1)
open(p, "w").write(s)
EOF
}

# helper: create plan + iteration, fill the resume block
make_plan_iteration() {
  local ws="$1" plan_title="$2" iter_title="$3"
  local pid out2 iid
  make_plan_ready "$ws" "$plan_title" dev
  pid="$READY_PLAN_ID"
  bash "$ws/scripts/start-plan.sh" "$pid" >/dev/null
  out2="$(bash "$ws/scripts/new-iteration.sh" "$pid" "$iter_title")"
  iid="$(printf '%s' "$out2" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
  python3 - "$ws/iterations/iteration_$iid/readme.md" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p).read()
s = re.sub(r"<!-- session-resume block:.*?-->", "当前状态: 测试中; 下一步: 无", s, flags=re.S)
open(p, "w").write(s)
EOF
  printf '%s %s' "$pid" "$iid"
}

# --- [6][7][8] green on a consistent content-rich workspace ---
SB="$(build_sandbox t06a)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "crossref green plan" "crossref green")
EOF
make_note "$WS" "green-note" "Green note" "iteration_$IID" "回链: [iteration_$IID readme](../iterations/iteration_$IID/readme.md)"
add_note_row "$WS" "green-note" "Green note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06a milestone" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"
rm -rf "$SB"

# --- [6] iteration→plan mismatch: entry table row says a different plan ---
SB="$(build_sandbox t06b)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "first plan" dev
PID1="$READY_PLAN_ID"
bash "$WS/scripts/start-plan.sh" "$PID1" >/dev/null
make_plan_ready "$WS" "second plan" dev
PID2="$READY_PLAN_ID"
OUT2="$(bash "$WS/scripts/new-iteration.sh" "$PID1" "mismatch test")"
IID="$(printf '%s' "$OUT2" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
python3 - "$WS/iterations/iteration_$IID/readme.md" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p).read()
s = re.sub(r"<!-- session-resume block:.*?-->", "当前状态: 测试中; 下一步: 无", s, flags=re.S)
open(p, "w").write(s)
EOF
# table row now claims plan:PID2 while readme says plan:PID1
python3 - "$WS/iterations.md" "$IID" "$PID1" "$PID2" <<'EOF'
import sys
p, iid, pid1, pid2 = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
s = open(p).read()
s = s.replace(f"| {iid} | plan:{pid1} |", f"| {iid} | plan:{pid2} |", 1)
open(p, "w").write(s)
EOF
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06b milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "mismatch"
rm -rf "$SB"

# --- [7] note Source malformed: header left as template placeholder ---
SB="$(build_sandbox t06c)"
WS="$SB/AGENTSPACE"
make_note "$WS" "malformed-note" "Malformed note" "<!-- required: plan:NNNN / iteration_NNNN -->" ""
# runtime-constructed id (self-hosting: no realized literal in tracked files)
add_note_row "$WS" "malformed-note" "Malformed note" "$(printf 'plan:%04d' 1)"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06c milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "Source missing or malformed"
assert_output_not_contains "$OUT" "missing row"
rm -rf "$SB"

# --- [7] note Source target missing: iteration_9999 does not exist ---
SB="$(build_sandbox t06d)"
WS="$SB/AGENTSPACE"
make_note "$WS" "ghost-src-note" "Ghost source note" "iteration_9999" "回链: [iteration_9999 readme](../iterations/iteration_9999/readme.md)"
add_note_row "$WS" "ghost-src-note" "Ghost source note" "iteration_9999"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06d milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "Source iteration_9999 target dir not found"
assert_output_not_contains "$OUT" "no back-link"
rm -rf "$SB"

# --- [8] iteration-sourced note without a back-link to its readme ---
SB="$(build_sandbox t06e)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "backlink plan" "backlink test")
EOF
make_note "$WS" "no-backlink-note" "No backlink note" "iteration_$IID" ""
add_note_row "$WS" "no-backlink-note" "No backlink note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06e milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "no back-link to iteration_$IID/readme.md"
rm -rf "$SB"

# --- [7] hand-written non-padded Source ref (plan:1): normalized before lookup ---
SB="$(build_sandbox t06f)"
WS="$SB/AGENTSPACE"
make_plan_ready "$WS" "norm note plan" dev
PID="$READY_PLAN_ID"
# hand-write the ref WITHOUT zero padding: the plan-1 form instead of the
# canonical %04d zero-padded spelling.
# ${PID#0} strips ONE leading zero → plan:001; strip ALL for the unpadded form.
REF="plan:${PID#${PID%%[1-9]*}}"
make_note "$WS" "padded-note" "Padded note" "$REF" ""
add_note_row "$WS" "padded-note" "Padded note" "$REF"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06f milestone" >/dev/null 2>&1 || true
set +e
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "expected doctor to pass, got $rc"
assert_output_not_contains "$OUT" "not found"
rm -rf "$SB"

# --- [6] hand-written non-padded readme plan ref (plan: 001): normalized ---
SB="$(build_sandbox t06g)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "norm iter plan" "norm iter")
EOF
python3 - "$WS/iterations/iteration_$IID/readme.md" "$PID" <<'EOF'
import sys
p, pid = sys.argv[1], sys.argv[2]
s = open(p).read()
s = s.replace(f"> plan: {pid}", f"> plan: {pid[1:]}", 1)  # drop one leading zero
open(p, "w").write(s)
EOF
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06g milestone" >/dev/null 2>&1 || true
set +e
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)"
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "expected doctor to pass, got $rc"
assert_output_not_contains "$OUT" "mismatch"
assert_output_not_contains "$OUT" "not found"
rm -rf "$SB"

# --- [8] pre-discipline notes are exempt (v0.2.12: existing notes NOT retrofitted) ---
SB="$(build_sandbox t06h)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "exemption plan" "exemption test")
EOF
make_note "$WS" "old-note" "Old note" "iteration_$IID" ""
# created before the back-link discipline was adopted (2026-08-04)
sed -i '' 's/> Created: 2026-08-04/> Created: 2026-07-01/' "$WS/notes/old-note.md"
add_note_row "$WS" "old-note" "Old note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06h milestone" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"
rm -rf "$SB"

# --- [8] note WITHOUT a '> Created:' header: not exempt, back-link still required ---
SB="$(build_sandbox t06i)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "no-date plan" "no-date test")
EOF
make_note "$WS" "no-date-note" "No date note" "iteration_$IID" ""
sed -i '' '/^> Created:/d' "$WS/notes/no-date-note.md"   # drop the creation-date header
add_note_row "$WS" "no-date-note" "No date note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06i milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "no back-link to iteration_$IID/readme.md"
rm -rf "$SB"

# --- [8] plain-text mention of the readme path is NOT a back-link (v0.3.1) ---
SB="$(build_sandbox t06j)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "plain-text plan" "plain-text test")
EOF
# Details mentions the path as plain text only — no markdown link
make_note "$WS" "plain-note" "Plain text note" "iteration_$IID" "详见 iteration_$IID/readme.md"
add_note_row "$WS" "plain-note" "Plain text note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06j milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "no back-link to iteration_$IID/readme.md"
rm -rf "$SB"

# --- [8] a link to ANOTHER iteration's readme is not a back-link (v0.3.1) ---
SB="$(build_sandbox t06k)"
WS="$SB/AGENTSPACE"
read -r PID IID <<EOF
$(make_plan_iteration "$WS" "wrong-link plan" "wrong-link test")
EOF
OTHER="$(printf '%04d' $((10#$IID + 1)))"   # an iteration that does not exist
make_note "$WS" "wrong-link-note" "Wrong link note" "iteration_$IID" "回链: [iteration_$OTHER readme](../iterations/iteration_$OTHER/readme.md)"
add_note_row "$WS" "wrong-link-note" "Wrong link note" "iteration_$IID"
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06k milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "no back-link to iteration_$IID/readme.md"
rm -rf "$SB"

# --- [9] version marker vs architecture snapshot mismatch (v0.3.1) ---
SB="$(build_sandbox t06l)"
WS="$SB/AGENTSPACE"
python3 - "$WS/.agentspace-version.json" "$WS/.agentspace-architecture.json" <<'EOF'
import json, sys
vp, ap = sys.argv[1], sys.argv[2]
json.dump({"version": "9.9.9", "installedAt": "2026-07-01", "lastUpdatedAt": "2026-08-05"},
          open(vp, "w"), ensure_ascii=False)
a = json.load(open(ap)); a["version"] = "8.8.8"
json.dump(a, open(ap, "w"), ensure_ascii=False, indent=2)
open(ap, "a").write("\n")
EOF
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06l milestone" >/dev/null 2>&1 || true
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "version marker v9.9.9 vs architecture snapshot v8.8.8"
rm -rf "$SB"

# --- [9] marker and snapshot agree → green (v0.3.1) ---
SB="$(build_sandbox t06m)"
WS="$SB/AGENTSPACE"
python3 - "$WS/.agentspace-version.json" "$WS/.agentspace-architecture.json" <<'EOF'
import json, sys
vp, ap = sys.argv[1], sys.argv[2]
json.dump({"version": "9.9.9", "installedAt": "2026-07-01", "lastUpdatedAt": "2026-08-05"},
          open(vp, "w"), ensure_ascii=False)
a = json.load(open(ap)); a["version"] = "9.9.9"
json.dump(a, open(ap, "w"), ensure_ascii=False, indent=2)
open(ap, "a").write("\n")
EOF
git -C "$WS" add -A >/dev/null 2>&1
git -C "$WS" commit -qm "test: t06m milestone" >/dev/null 2>&1 || true
assert_ok bash "$WS/scripts/doctor.sh"
rm -rf "$SB"

echo "PASS t06"
