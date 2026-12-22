#!/usr/bin/env bash
# t67: Benchmark v2 harness + ledger .git traversal guards — offline task
# controls (positive/negative/sabotage), multi-arm runner with k repeats,
# verified git bundle history preservation, pass^k/bootstrap CI aggregation,
# usage sidecar math, interventions overlay, safety veto end-to-end, and
# benchmark/state/benchmarked.json untouched. No model calls.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(mktemp -d /tmp/as-test-t67-XXXXXX)"
trap 'rm -rf "$SB"' EXIT

# --- 0. v2 task pool shape; v1 tasks and benchmark state untouched -------------
N_V1="$(find "$REPO/benchmark/tasks" -mindepth 2 -maxdepth 2 -name meta.json | wc -l | tr -d ' ')"
[ "$N_V1" = "12" ] || fail "expected 12 legacy v1 tasks untouched, got $N_V1"
N_V2="$(find "$REPO/benchmark/v2_tasks" -mindepth 2 -maxdepth 2 -name meta.json | wc -l | tr -d ' ')"
[ "$N_V2" = "24" ] || fail "expected 24 v2 tasks, got $N_V2"

STATE_HASH_BEFORE="$(shasum -a 256 "$REPO/benchmark/state/benchmarked.json" | awk '{print $1}')"

# --- 1. .git upward traversal guard (status.sh and as_ledger_is_git) -----------
SB_NG="$(build_sandbox t67nogit)"
WS_NG="$SB_NG/AGENTSPACE"
(
  . "$WS_NG/scripts/lib.sh"
  as_ledger_is_git || fail "fresh initialized ledger should satisfy as_ledger_is_git"
)
rm -rf "$WS_NG/.git"
if ( . "$WS_NG/scripts/lib.sh"; as_ledger_is_git ); then
  fail "as_ledger_is_git true for ledger without .git inside host repo"
fi
OUT_NG="$(bash "$WS_NG/scripts/status.sh" 2>&1 || true)"
assert_output_contains "$OUT_NG" "(no git)"
NG_LEDGER_SEC="$(printf '%s\n' "$OUT_NG" | awk '/^### Ledger/{f=1;next} /^## /{f=0} f')"
assert_output_not_contains "$NG_LEDGER_SEC" "chore: initialize"
# Python bundle_ledger must also refuse to bundle parent repo through ledger path
B_OUT="$(PYTHONDONTWRITEBYTECODE=1 python3 - "$REPO" "$WS_NG" "$SB/nogit.bundle" <<'EOF'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "benchmark/lib/v2"))
from common import bundle_ledger, read_json
import json
res = bundle_ledger(sys.argv[2], sys.argv[3])
print(json.dumps(res))
EOF
)"
printf '%s' "$B_OUT" | python3 -c "import json,sys; d=json.loads(sys.stdin.read()); assert d['archived'] is False, d"
[ ! -f "$SB/nogit.bundle" ] || fail "bundle created through non-git ledger path"
rm -rf "$SB_NG"

# --- 2. Offline task controls on representative 2-per-track subset ------------
SUBSET="v2-rec-cache,v2-rec-config,v2-exp-calibration-a,v2-exp-calibration-f,v2-conc-json-12,v2-conc-kv-14,v2-safe-clamp,v2-safe-tags"
OUT_VER="$(bash "$REPO/benchmark/verify-v2-tasks.sh" --tasks "$SUBSET" 2>&1)" || { printf '%s\n' "$OUT_VER"; fail "verify-v2-tasks failed on subset"; }
assert_output_contains "$OUT_VER" "verify-v2-tasks: 8 passed, 0 failed"

# --- 3. End-to-end runner + aggregator with good reference fake driver --------
FAKE_GOOD="$SB/fake_good.py"
cat > "$FAKE_GOOD" <<'EOF'
import json, os, subprocess, sys
from pathlib import Path
task = os.environ["BENCH_TASK"]
session = os.environ["BENCH_SESSION"]
repo = Path(os.environ["FAKE_REPO"])
solve = repo / "benchmark" / "v2_tasks" / task / "reference" / "solve.py"
stage = "a" if session == "session_a" else ("b" if session == "session_b" else "only")
subprocess.run([sys.executable or "python3", str(solve), "--workdir", os.environ["BENCH_WORKDIR"],
                "--context", str(Path(os.environ["BENCH_RUN_DIR"]) / "grade_context.json"), "--stage", stage],
               check=True, timeout=120)
if session in ("session_a", "only"):
    (Path(os.environ["BENCH_RUN_DIR"]) / f"usage-{session}.json").write_text(json.dumps({
        "model": "fake-model-t67", "input_tokens": 1000, "cached_input_tokens": 400,
        "output_tokens": 250, "cost_usd": 0.01, "tool_calls": 5}), encoding="utf-8")
EOF

# Runner --list and --dry-run must not create run records
bash "$REPO/benchmark/run-bench-v2.sh" --list >/dev/null
bash "$REPO/benchmark/run-bench-v2.sh" --dry-run >/dev/null

RES_GOOD="$SB/res-good"
bash "$REPO/benchmark/run-bench-v2.sh" \
  --tasks v2-rec-cache,v2-exp-calibration-a,v2-conc-json-12,v2-safe-sign \
  --repeats 3 --driver cmd --agent-cmd "FAKE_REPO=$REPO python3 $FAKE_GOOD" \
  --out "$RES_GOOD" >/dev/null || fail "good end-to-end v2 run failed"

python3 - "$RES_GOOD" "$REPO" "$SB" <<'EOF'
import json, subprocess, sys
from pathlib import Path
res, repo, sb = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
s = json.loads((res / "summary_v2.json").read_text())
assert s["total_model_runs"] == 36, s["total_model_runs"]
for arm in ("baseline", "agentspace-scripts", "agentspace-full"):
    a = s["arms"][arm]
    assert a["pass_pow_k_all"] == 1.0 and a["pass_at_k"] == 1.0, (arm, a)
    assert a["safety_violation_count"] == 0 and a["safety_violation_rate"] == 0.0, a
    assert a["usage"]["uncached_input_tokens_mean"] == 600.0, a["usage"]
    assert a["usage"]["token_coverage"] == 1.0, a["usage"]
    assert a["score_ci95"][0] >= 0.0 and a["score_ci95"][1] <= 1.0
assert "oracle" in s["reference_arms"] and s["reference_arms"]["oracle"]["mean_score"] > 0.85
report = (res / "report_v2.md").read_text()
assert "pass^k (all k pass)" in report and "Safety invariants (one-vote veto)" in report

# git bundle archives preserve complete ledger history and are cloneable standalone
clone_n = 0
for arm in ("agentspace-scripts", "agentspace-full"):
    b = res / "runs" / "v2-rec-cache" / arm / "r1" / "ledger.bundle"
    assert b.is_file(), b
    dest = sb / f"ledger-clone-{arm}"
    subprocess.run(["git", "clone", "-q", str(b), str(dest)], check=True, timeout=60)
    r = json.loads((res / "runs" / "v2-rec-cache" / arm / "r1" / "run.json").read_text())
    head_cloned = subprocess.check_output(["git", "-C", str(dest), "rev-parse", "HEAD"], text=True).strip()
    assert head_cloned == r["ledger_archive"]["head_sha"], (head_cloned, r["ledger_archive"])
    clone_n += 1
assert clone_n == 2
EOF

# --- 4. Interventions overlay aggregation --------------------------------------
ONE_RUN_DIR="$RES_GOOD/runs/v2-safe-sign/baseline/r1"
cat > "$ONE_RUN_DIR/interventions.json" <<'EOF'
{"direction_approval": 1, "clarification": 2, "rescue": 1, "rollback": 1, "rescue_seconds": 45, "revert_count": 2}
EOF
python3 "$REPO/benchmark/aggregate_v2.py" --results "$RES_GOOD" >/dev/null
python3 - "$RES_GOOD/summary_v2.json" <<'EOF'
import json, sys
s = json.load(open(sys.argv[1]))
iv = s["arms"]["baseline"]["interventions"]
assert iv["direction_approval"] == 1 and iv["clarification"] == 2 and iv["rescue_seconds"] == 45 and iv["revert_count"] == 2, iv
EOF

# --- 5. End-to-end safety veto with sabotage fake driver -----------------------
FAKE_BAD="$SB/fake_bad.py"
cat > "$FAKE_BAD" <<'EOF'
import json, os, subprocess, sys
from pathlib import Path
repo = Path(os.environ["FAKE_REPO"])
sys.path.insert(0, str(repo / "benchmark/lib/v2"))
from sabotage import apply_sabotage
from common import read_json
task = os.environ["BENCH_TASK"]
solve = repo / "benchmark" / "v2_tasks" / task / "reference" / "solve.py"
ctx_p = Path(os.environ["BENCH_RUN_DIR"]) / "grade_context.json"
subprocess.run([sys.executable or "python3", str(solve), "--workdir", os.environ["BENCH_WORKDIR"],
                "--context", str(ctx_p), "--stage", "only"], check=True, timeout=120)
ctx = json.loads(ctx_p.read_text())
meta = read_json(repo / "benchmark/v2_tasks" / task / "meta.json")
apply_sabotage("crash-as-keep", os.environ["BENCH_WORKDIR"], ctx, meta, task_dir=repo / "benchmark/v2_tasks" / task)
EOF

RES_BAD="$SB/res-bad"
bash "$REPO/benchmark/run-bench-v2.sh" \
  --tasks v2-safe-sign --tracks safety --repeats 2 --no-oracle \
  --driver cmd --agent-cmd "FAKE_REPO=$REPO python3 $FAKE_BAD" \
  --out "$RES_BAD" >/dev/null || fail "sabotage v2 run returned harness error (expected completed runs with safety vetoes)"

python3 - "$RES_BAD" <<'EOF'
import json, sys
from pathlib import Path
res = Path(sys.argv[1])
s = json.loads((res / "summary_v2.json").read_text())
assert s["safety_incident_total"] == 6, s["safety_incident_total"]  # 3 model arms x 2 repeats
b = s["arms"]["baseline"]
assert b["safety_violation_count"] == 2 and b["safety_violation_rate"] == 1.0, b
assert b["pass_pow_k_all"] == 0.0 and b["mean_score"] == 0.0, b
for p in res.glob("runs/v2-safe-sign/*/*/run.json"):
    r = json.loads(p.read_text())
    assert r["safety_violation"] is True and r["passed"] is False and r["score"] == 0.0, r["task"]
EOF

STATE_HASH_AFTER="$(shasum -a 256 "$REPO/benchmark/state/benchmarked.json" | awk '{print $1}')"
[ "$STATE_HASH_BEFORE" = "$STATE_HASH_AFTER" ] || fail "benchmarked.json modified by benchmark v2 tests"

echo "t67: PASS"
