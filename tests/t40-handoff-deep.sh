#!/usr/bin/env bash
# t40: layered deep handoff — draft/check/finalize/archive, transcript pruning,
# recent-window fidelity, standalone root and the ZCode DB adapter.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t40)"
WS="$SB/AGENTSPACE"
HS="$WS/scripts/handoff.sh"
EX="$REPO/skills/agentspace-handoff/scripts/handoff_extract.py"
WRAP="$REPO/skills/agentspace-handoff/scripts/handoff.sh"
FIX="$SB/fixture.jsonl"

# 60 turns: repeated reads, long outputs, an error, a late user correction and
# a hidden reasoning block that must never reach the handoff.
python3 - "$FIX" <<'PY'
import json, sys
rows = [
    {"type": "system", "message": {"role": "system", "content": "system prompt must be dropped"}},
]
for i in range(60):
    rows.append({"type": "user", "message": {"role": "user", "content": "Turn %d: fix the parser edge case." % i}})
    rows.append({"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "thinking", "thinking": "hidden reasoning must be dropped"},
        {"type": "text", "text": "Reading parser.py and running the tests for turn %d." % i},
        {"type": "tool_use", "id": "read-%d" % i, "name": "read_file", "input": {"path": "/repo/parser.py"}},
    ]}})
    rows.append({"type": "user", "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "read-%d" % i, "content": "parser body " * 500},
    ]}})
    rows.append({"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "tool_use", "id": "bash-%d" % i, "name": "Bash", "input": {"command": "pytest -q"}},
    ]}})
    rows.append({"type": "user", "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "bash-%d" % i,
         "content": "FAILED test_parser.py::test_edge - AssertionError %d\n" % i + ("trace line\n" * 200)},
    ]}})
    if i == 58:
        rows.append({"type": "user", "message": {"role": "user", "content": "Correction: do not use regex; it cannot count nesting."}})
with open(sys.argv[1], "w") as handle:
    for row in rows:
        handle.write(json.dumps(row) + "\n")
PY

# --- draft: extractor fills timeline + recent window, no index row yet ---
OUT="$(bash "$HS" --produce --draft --name deep-eval --description "deep eval" \
  --transcript "$FIX" --extractor "$EX" --profile deep 2>&1)"
assert_output_contains "$OUT" "handoff draft produced"
DRAFT="$WS/handoff/.drafts/handoff_deep-eval.md"
[ -f "$DRAFT" ] || fail "draft file missing"
assert_not_contains "$WS/handoff/index.md" "deep-eval"
assert_contains "$DRAFT" "## Session evolution"
assert_contains "$DRAFT" "## Recent window (mechanically extracted, budgeted)"
assert_contains "$DRAFT" "Correction: do not use regex"
assert_not_contains "$DRAFT" "hidden reasoning"
assert_not_contains "$DRAFT" "system prompt must be dropped"
assert_contains "$DRAFT" "[truncated"
assert_contains "$DRAFT" "earlier reads collapsed"
assert_contains "$DRAFT" "Session evolution"

# --- empty draft must fail the check ---
OUT="$(bash "$HS" --check --draft --name deep-eval --extractor "$EX" --profile deep 2>&1 || true)"
assert_output_contains "$OUT" "empty section: Next steps"

# --- fill the curated sections (the agent's job), keep the recent window ---
python3 - "$DRAFT" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
fills = {
    "How to resume": "1. Read Current state and Next steps.\n2. Do not retry the regex path.",
    "Project context": "AGENTSPACE plugin; bash + python3; self-test.sh.",
    "Objective & constraints": "Fix the parser edge case; keep Python 3.6 compatibility.",
    "Current state": "Branch main; parser test fails; no uncommitted code.",
    "Session evolution": "- U: reported nested-bracket failure.\n- A: reproduced it; chose a scanner.\n- D: regex rejected (no nesting count).",
    "Decisions & rationale": "Scanner | counts nesting | regex rejected.",
    "Dead ends / do not retry": "Regex replacement fails on nested brackets.",
    "This session": "Reproduced; added a failing test; drafted the scanner.",
    "Next steps": "1. Implement the scanner.\n2. Run pytest tests/test_parser.py -q.\n3. Close the iteration.",
    "Open questions": "Reject or repair unbalanced input? Needs the user's call.",
    "Files & verification": "- parser.py\n- tests/test_parser.py\n- pytest -q -> FAILED before the fix",
    "References": "docs/parser.md / parser.py:42",
}
for name, body in fills.items():
    pattern = re.compile(r"(^## %s\n)(.*?)(?=^## |\Z)" % re.escape(name), re.M | re.S)
    text = pattern.sub(lambda m: m.group(1) + "\n" + body + "\n\n", text, count=1)
open(path, "w", encoding="utf-8").write(text)
PY

OUT="$(bash "$HS" --check --draft --name deep-eval --extractor "$EX" --profile deep --strict 2>&1)"
assert_output_contains "$OUT" "handoff check"
assert_output_not_contains "$OUT" "error:"

OUT="$(bash "$HS" --finalize --name deep-eval --description "deep eval" --extractor "$EX" --profile deep 2>&1)"
assert_output_contains "$OUT" "handoff finalized"
[ -f "$WS/handoff/handoff_deep-eval.md" ] || fail "final handoff missing"
[ ! -f "$DRAFT" ] || fail "draft survived finalize"
assert_contains "$WS/handoff/index.md" "| deep-eval | deep eval | handoff_deep-eval.md |"

# --- archive keeps the content but removes the pending row ---
OUT="$(bash "$HS" --consume --archive --name deep-eval 2>&1)"
assert_output_contains "$OUT" "handoff archived"
[ -f "$WS/handoff/archive/handoff_deep-eval.md" ] || fail "archive file missing"
assert_not_contains "$WS/handoff/index.md" "deep-eval"
[ -z "$(git -C "$WS" status --porcelain --untracked-files=all -- handoff/archive)" ] \
  || fail "archived handoff is not gitignored"

# --- archive refuses to overwrite an existing archive entry ---
OUT="$(bash "$HS" --produce --name deep-eval --description "second" \
  --transcript "$FIX" --extractor "$EX" --profile compact 2>&1)"
assert_output_contains "$OUT" "handoff produced"
[ -f "$WS/handoff/handoff_deep-eval.md" ] || fail "second handoff file missing"
set +e
OUT="$(bash "$HS" --consume --archive --name deep-eval 2>&1)"
RC=$?
set -e
[ "$RC" -ne 0 ] || fail "archive overwrite was accepted"
assert_output_contains "$OUT" "archive target already exists"
[ -f "$WS/handoff/handoff_deep-eval.md" ] || fail "refused archive lost the handoff file"
bash "$HS" --consume --name deep-eval >/dev/null 2>&1

# --- standalone: no AGENTSPACE, wrapper defaults to ./.handoff ---
SBS="$(mktemp -d "/tmp/as-test-t40-standalone-XXXXXX")"
cp "$FIX" "$SBS/fixture.jsonl"
(
  cd "$SBS"
  OUT="$(bash "$WRAP" --produce --draft --name standalone --description "standalone" \
    --transcript fixture.jsonl --profile standard 2>&1)"
  printf '%s' "$OUT" | grep -Fq "handoff draft produced" || exit 1
  [ -f ".handoff/.drafts/handoff_standalone.md" ] || exit 1
  python3 - ".handoff/.drafts/handoff_standalone.md" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
for name in ("How to resume", "Project context", "Objective & constraints", "Current state",
             "Session evolution", "Decisions & rationale", "Dead ends / do not retry",
             "This session", "Next steps", "Open questions", "Files & verification", "References"):
    pattern = re.compile(r"(^## %s\n)(.*?)(?=^## |\Z)" % re.escape(name), re.M | re.S)
    text = pattern.sub(lambda m: m.group(1) + "\nFilled for the standalone test.\n\n", text, count=1)
open(path, "w", encoding="utf-8").write(text)
PY
  OUT="$(bash "$WRAP" --check --draft --name standalone --profile standard 2>&1)"
  printf '%s' "$OUT" | grep -Fq "handoff check" || exit 1
  OUT="$(bash "$WRAP" --finalize --name standalone --description "standalone" --profile standard 2>&1)"
  printf '%s' "$OUT" | grep -Fq "handoff finalized" || exit 1
  OUT="$(bash "$WRAP" --list 2>&1)"
  printf '%s' "$OUT" | grep -Fq "standalone | standalone" || exit 1
  OUT="$(bash "$WRAP" --consume --name standalone 2>&1)"
  printf '%s' "$OUT" | grep -Fq "handoff consumed" || exit 1
  [ ! -f ".handoff/handoff_standalone.md" ] || exit 1
) || fail "standalone flow failed"
rm -rf "$SBS"

# --- ZCode DB adapter: the fixture schema mirrors session/message/part ---
ZDB="$SB/zcode.sqlite"
python3 - "$ZDB" "$SB" <<'PY'
import json, sqlite3, sys
db, root = sys.argv[1], sys.argv[2]
conn = sqlite3.connect(db)
conn.executescript("""
create table session (id text primary key, directory text, owner_project_path text, parent_id text, time_updated integer, time_deleted integer);
create table message (id text primary key, session_id text, time_created integer, sequence integer, data text);
create table part (id text primary key, message_id text, session_id text, time_created integer, sequence integer, data text);
""")
conn.execute("insert into session values (?,?,?,?,?,?)", ("s1", root, root, None, 100, None))
rows = [
    ("m1", {"role": "user"}, [("p1", {"type": "text", "text": "DB user request."})]),
    ("m2", {"role": "assistant"}, [
        ("p2", {"type": "reasoning", "text": "db hidden reasoning"}),
        ("p3", {"type": "text", "text": "DB assistant decision."}),
    ]),
]
seq = 0
for mid, mdata, parts in rows:
    conn.execute("insert into message values (?,?,?,?,?)", (mid, "s1", seq, seq, json.dumps(mdata)))
    seq += 1
    for pid, pdata in parts:
        conn.execute("insert into part values (?,?,?,?,?,?)", (pid, mid, "s1", seq, seq, json.dumps(pdata)))
        seq += 1
conn.commit()
conn.close()
PY
OUT="$(bash "$HS" --produce --draft --name zdb --description "zdb" \
  --db "$ZDB" --session s1 --extractor "$EX" --profile standard 2>&1)"
assert_output_contains "$OUT" "handoff draft produced"
ZDB_FILE="$WS/handoff/.drafts/handoff_zdb.md"
assert_contains "$ZDB_FILE" "DB user request."
assert_contains "$ZDB_FILE" "DB assistant decision."
assert_not_contains "$ZDB_FILE" "db hidden reasoning"

# --- wrapper default: resolve the latest local session without explicit source flags ---
FAKEHOME="$(dirname "$SB")/fakehome"
mkdir -p "$FAKEHOME/.zcode/cli/db"
cp "$ZDB" "$FAKEHOME/.zcode/cli/db/db.sqlite"
OUT="$(cd "$SB" && HOME="$FAKEHOME" bash "$WRAP" --produce --draft \
  --name auto-source --description "auto source" --profile standard 2>&1)"
assert_output_contains "$OUT" "handoff draft produced"
AUTO_FILE="$WS/handoff/.drafts/handoff_auto-source.md"
[ -f "$AUTO_FILE" ] || fail "auto-source draft missing"
assert_contains "$AUTO_FILE" "DB user request."
assert_contains "$AUTO_FILE" "DB assistant decision."
assert_not_contains "$AUTO_FILE" "db hidden reasoning"

# --- wrapper default: no local session falls back to agent-authored sections ---
EMPTYHOME="$(dirname "$SB")/emptyhome"
mkdir -p "$EMPTYHOME"
OUT="$(cd "$SB" && HOME="$EMPTYHOME" bash "$WRAP" --produce --draft \
  --name auto-fallback --description "fallback" --profile standard 2>&1)"
assert_output_contains "$OUT" "handoff draft produced"
assert_output_contains "$OUT" "agent-authored fallback"
FALLBACK_FILE="$WS/handoff/.drafts/handoff_auto-fallback.md"
[ -f "$FALLBACK_FILE" ] || fail "fallback draft missing"
assert_contains "$FALLBACK_FILE" "source: agent"
assert_contains "$FALLBACK_FILE" "source_tokens: 0"

rm -rf "$SB" "$FAKEHOME" "$EMPTYHOME"
echo "PASS t40"
