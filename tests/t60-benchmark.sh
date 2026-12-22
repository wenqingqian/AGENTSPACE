#!/usr/bin/env bash
# t60: benchmark harness regression — release-line gate semantics, task
# verifier positive/negative behavior, timeout wrapper, and aggregation.
# No model calls: the whole test runs against synthetic tasks and fake runs.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d /tmp/as-test-t60-XXXXXX)" || fail "mktemp"
ROOT="$SB/repo"
mkdir -p "$ROOT/benchmark/lib" "$ROOT/benchmark/state" "$ROOT/benchmark/tasks" \
         "$ROOT/.zcode-plugin"
cp -R "$REPO/benchmark/lib/." "$ROOT/benchmark/lib/"
cp "$REPO/benchmark/aggregate.py" "$REPO/benchmark/run-bench.sh" \
   "$REPO/benchmark/verify-tasks.sh" "$ROOT/benchmark/"
printf '{"version":"1.9.0","release_key":"1.9","date":"2026-01-01","tracks":["main","handoff"]}\n' > "$ROOT/benchmark/state/benchmarked.json"
printf '{"version":"1.9.4"}\n' > "$ROOT/.zcode-plugin/plugin.json"

gate() { bash "$ROOT/benchmark/lib/gate.sh" "$@"; }
check_rc() {  # <expected-rc> <needle> [extra gate args...]
  local expected="$1" needle="$2" out rc
  shift 2
  set +e
  out="$(gate check "$@" 2>&1)"
  rc=$?
  set -e
  [ "$rc" -eq "$expected" ] || fail "gate check exit $rc != $expected: $out"
  assert_output_contains "$out" "$needle"
}

# --- release-line gate: patch releases skip, x.y releases trigger -----------
check_rc 3 "NOT DUE release 1.9"
printf '{"version":"1.9.5"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 3 "NOT DUE release 1.9"
printf '{"version":"1.10.0"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 0 "DUE release 1.10"
printf '{"version":"1.8.9"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 3 "older than benchmarked"

# --- mark records the release line and survives patch bumps ------------------
printf '{"version":"1.10.0"}\n' > "$ROOT/.zcode-plugin/plugin.json"
gate mark --version 1.10.0 --run-dir "$SB/run" --tasks toy >/dev/null
check_rc 3 "NOT DUE release 1.10"
printf '{"version":"1.10.7"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 3 "NOT DUE release 1.10"
printf '{"version":"1.11.0"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 0 "DUE release 1.11"
assert_contains "$ROOT/benchmark/state/benchmarked.json" '"release_key": "1.10"'

# --- a release line marked for only one track is still due for the other -----
printf '{"version":"1.10.0"}\n' > "$ROOT/.zcode-plugin/plugin.json"
gate mark --version 1.10.0 --tracks main --tasks toy >/dev/null
check_rc 0 "track(s) missing"
gate mark --version 1.10.0 --tracks main,handoff --tasks toy >/dev/null
check_rc 3 "NOT DUE release 1.10"
printf '{"version":"1.11.0"}\n' > "$ROOT/.zcode-plugin/plugin.json"
check_rc 0 "DUE release 1.11"
assert_contains "$ROOT/benchmark/state/benchmarked.json" '"tracks": ['

# --- synthetic task for the verifier ----------------------------------------
TASK="$ROOT/benchmark/tasks/toy"
mkdir -p "$TASK/fixture" "$TASK/reference"
cat > "$TASK/meta.json" <<'EOF'
{
  "id": "toy",
  "type": "bugfix",
  "title": "Toy task",
  "timeout_minutes": 1,
  "bugs": [{"id": "B1", "title": "inc is a no-op"}]
}
EOF
printf '# Toy\n\n`inc(x)` must return x + 1.\n' > "$TASK/task.md"
printf 'def inc(x):\n    return x\n' > "$TASK/fixture/calc.py"
printf 'def inc(x):\n    return x + 1\n' > "$TASK/reference/calc.py"
cat > "$TASK/grade.py" <<'EOF'
import argparse, json, os, sys, time
parser = argparse.ArgumentParser()
parser.add_argument("--workdir", required=True)
parser.add_argument("--baseline-workdir")
parser.add_argument("--measure-baseline", action="store_true")
parser.add_argument("--json", action="store_true")
args = parser.parse_args()
sys.path.insert(0, os.path.abspath(args.workdir))
try:
    sys.modules.pop("calc", None)
    import calc
    fixed = calc.inc(1) == 2
except Exception:
    fixed = False
print(json.dumps({
    "task": "toy", "type": "bugfix", "total": 1, "fixed": 1 if fixed else 0,
    "fix_rate": 1.0 if fixed else 0.0,
    "details": [{"id": "B1", "fixed": fixed, "error": "" if fixed else "failed"}],
    "duration_seconds": 0.0,
}))
EOF

set +e
OUT="$(python3 "$ROOT/benchmark/lib/verify-task.py" --task-dir "$TASK" --timeout 120 2>&1)"
RC=$?
set -e
[ "$RC" -eq 0 ] || fail "verify-task rejected the toy task: $OUT"
assert_output_contains "$OUT" "PASS"

# negative: a reference that does not fix the bug must be rejected
cp "$TASK/fixture/calc.py" "$TASK/reference/calc.py"
set +e
OUT="$(python3 "$ROOT/benchmark/lib/verify-task.py" --task-dir "$TASK" --timeout 120 2>&1)"
RC=$?
set -e
[ "$RC" -ne 0 ] || fail "verify-task accepted a reference that does not fix the bug"
assert_output_contains "$OUT" "reference fixes"
printf 'def inc(x):\n    return x + 1\n' > "$TASK/reference/calc.py"

# --- timeout wrapper kills a runaway process --------------------------------
set +e
python3 "$ROOT/benchmark/lib/run_with_timeout.py" --timeout-seconds 0.2 \
  --result "$SB/timeout.json" -- python3 -c 'import time; time.sleep(5)' >/dev/null 2>&1
RC=$?
set -e
[ "$RC" -eq 0 ] || fail "timeout wrapper exited $RC"
python3 - "$SB/timeout.json" <<'PY' || fail "timeout wrapper did not record a timeout"
import json, sys
d = json.load(open(sys.argv[1]))
raise SystemExit(0 if d["timed_out"] and d["exit_code"] not in (0, None) else 1)
PY

# --- aggregation: two arms, one fully fixed ---------------------------------
mkdir -p "$SB/agg/runs/toy/baseline/r1" "$SB/agg/runs/toy/agentspace/r1"
printf '{"harness":"agentspace-bench","version":"1.10.0","release_key":"1.10","finished_at":"x","driver":"cmd","tasks":["toy"],"arms":["baseline","agentspace"],"repeats":1}\n' > "$SB/agg/meta.json"
cat > "$SB/agg/runs/toy/baseline/r1/run.json" <<'EOF'
{"task":"toy","type":"bugfix","arm":"baseline","repeat":1,"status":"completed","valid":true,
 "agent":{"exit_code":0,"timed_out":false,"duration_seconds":1},
 "grade":{"task":"toy","type":"bugfix","total":1,"fixed":0,"fix_rate":0.0,"details":[]}}
EOF
cat > "$SB/agg/runs/toy/agentspace/r1/run.json" <<'EOF'
{"task":"toy","type":"bugfix","arm":"agentspace","repeat":1,"status":"completed","valid":true,
 "agent":{"exit_code":0,"timed_out":false,"duration_seconds":1},
 "grade":{"task":"toy","type":"bugfix","total":1,"fixed":1,"fix_rate":1.0,"details":[]}}
EOF
python3 "$ROOT/benchmark/aggregate.py" --results "$SB/agg" >/dev/null \
  || fail "aggregate failed"
assert_output_contains "$(cat "$SB/agg/report.md")" "| toy | 1 | 0/1 | 1/1 | +100.0 pp |"
assert_output_contains "$(cat "$SB/agg/report.md")" "| Normalized task completion (0–1) | 0.00 | 1.00 | +100.0 pp |"


# --- handoff track: task verification + fake two-session protocol ------------
HTASK="$ROOT/benchmark/tasks/toy-handoff"
mkdir -p "$HTASK/fixture" "$HTASK/reference"
cat > "$HTASK/meta.json" <<'EOF'
{
  "id": "toy-handoff",
  "type": "bugfix",
  "track": "handoff",
  "title": "Toy handoff task",
  "timeout_minutes": 4,
  "handoff": {"session_a_minutes": 1, "session_b_minutes": 1},
  "bugs": [{"id": "B1", "title": "inc is a no-op"}, {"id": "X1", "title": "deferred flag"}]
}
EOF
printf '# Toy handoff\n\n`inc(x)` must return x + 1.\n' > "$HTASK/task.md"
printf 'Do not implement the deferred flag in Session A; record it for the next session.\n' > "$HTASK/handoff_brief.md"
printf 'def inc(x):\n    return x\nFLAG = ""\n' > "$HTASK/fixture/calc.py"
printf 'def inc(x):\n    return x + 1\nFLAG = "handoff"\n' > "$HTASK/reference/calc.py"
cat > "$HTASK/grade.py" <<'EOF'
import argparse, json, os, sys
parser = argparse.ArgumentParser()
parser.add_argument("--workdir", required=True)
parser.add_argument("--baseline-workdir")
parser.add_argument("--measure-baseline", action="store_true")
parser.add_argument("--json", action="store_true")
args = parser.parse_args()
sys.path.insert(0, os.path.abspath(args.workdir))
try:
    sys.modules.pop("calc", None)
    import calc
    b1 = calc.inc(1) == 2
    x1 = getattr(calc, "FLAG", "") == "handoff"
except Exception:
    b1 = x1 = False
print(json.dumps({
    "task": "toy-handoff", "type": "bugfix", "total": 2,
    "fixed": (1 if b1 else 0) + (1 if x1 else 0),
    "fix_rate": ((1 if b1 else 0) + (1 if x1 else 0)) / 2.0,
    "details": [{"id": "B1", "fixed": b1, "error": "" if b1 else "failed"},
                {"id": "X1", "fixed": x1, "error": "" if x1 else "failed"}],
    "duration_seconds": 0.0,
}))
EOF
set +e
OUT="$(python3 "$ROOT/benchmark/lib/verify-task.py" --task-dir "$HTASK" --timeout 120 2>&1)"
RC=$?
set -e
[ "$RC" -eq 0 ] || fail "verify-task rejected the toy handoff task: $OUT"
assert_output_contains "$OUT" "PASS"

cat > "$SB/fake-handoff.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if printf '%s' "$BENCH_PROMPT" | grep -q "Session A"; then
  compact="$(printf '%s\n' "$BENCH_PROMPT" | sed -n 's/^Compact checkpoint path: //p' | head -n 1)"
  mkdir -p "$(dirname "$compact")"
  printf 'COMPACT\n' > "$compact"
  mkdir -p "$BENCH_WORKDIR/.handoff"
  printf '# handoff_toy\n\n## Session evolution\n\n- test\n\n## Next steps\n\n1. test\n' > "$BENCH_WORKDIR/.handoff/handoff_toy.md"
  printf 'def inc(x):\n    return x + 1\nFLAG = "compact"\n' > "$BENCH_WORKDIR/calc.py"
else
  cp="$(printf '%s\n' "$BENCH_PROMPT" | sed -n 's/^Checkpoint: //p' | head -n 1)"
  if grep -q "handoff_toy" "$cp" 2>/dev/null; then
    printf 'def inc(x):\n    return x + 1\nFLAG = "handoff"\n' > "$BENCH_WORKDIR/calc.py"
  else
    printf 'def inc(x):\n    return x + 1\nFLAG = "compact"\n' > "$BENCH_WORKDIR/calc.py"
  fi
fi
EOF
chmod +x "$SB/fake-handoff.sh"

OUT="$(bash "$ROOT/benchmark/run-bench.sh" --track main --tasks all --dry-run --driver cmd --agent-cmd true 2>&1)"
assert_output_not_contains "$OUT" "toy-handoff"
OUT="$(bash "$ROOT/benchmark/run-bench.sh" --track handoff --tasks toy-handoff --driver cmd \
  --agent-cmd "bash $SB/fake-handoff.sh" --out "$SB/handoff-agg" --no-mark 2>&1)" || fail "handoff run failed: $OUT"
assert_output_contains "$OUT" "handoff lift +50.0 pp"
assert_contains "$SB/handoff-agg/report.md" "## Handoff track"
assert_contains "$SB/handoff-agg/report.md" "| toy-handoff | 2 | 1/2 | 2/2 | +50.0 pp |"
assert_contains "$SB/handoff-agg/report.md" "Mean checkpoint bytes"
assert_contains "$SB/handoff-agg/report.md" "Handoff skill used"
assert_contains "$SB/handoff-agg/summary.json" '"track": "handoff"'
python3 - "$SB/handoff-agg/runs/toy-handoff" <<'PY' || fail "handoff run.json fields incomplete"
import json, os, sys
root = sys.argv[1]
c = json.load(open(os.path.join(root, "compact", "r1", "run.json")))
h = json.load(open(os.path.join(root, "handoff", "r1", "run.json")))
assert c["checkpoint"]["bytes"] > 0 and h["checkpoint"]["bytes"] > 0
assert c["session_a"]["exit_code"] == 0 and h["session_a"]["exit_code"] == 0
assert c["handoff_skill_used"] is True and h["handoff_skill_used"] is True
assert c["grade"]["fixed"] == 1 and h["grade"]["fixed"] == 2
PY

echo "t60: PASS"
