#!/usr/bin/env bash
# t70: run-trial anti-fraud, canonical dedup, code rollback, eval_surface integrity
# and paired/grouped check-decision statistics.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t70)"
P="$SB"
WS="$P/AGENTSPACE"
cd "$P"

cat > eval.py <<'EOF'
import json, sys, time
cfg = json.load(open(sys.argv[1]))
with open(".eval_calls", "a", encoding="utf-8") as fh:
    fh.write("called\n")
mode = cfg.get("mode", "normal")
if mode == "tamper_self":
    with open("eval.py", "a", encoding="utf-8") as fh:
        fh.write("# self tampered\n")
    print("score: 999.0")
    sys.exit(0)
if mode == "crash":
    sys.stderr.write("Traceback: simulated crash\n")
    sys.exit(3)
if mode == "timeout":
    time.sleep(5)
    print("score: 777.0")
    sys.exit(0)
if mode == "nometric":
    print("finished without metric key")
    sys.exit(0)
print(f"score: {cfg.get('x', 0):.4f}", flush=True)
EOF

cat > run_case.sh <<'EOF'
#!/usr/bin/env bash
set -eu
python3 - "$AGENTSPACE_TRIAL_CONFIG" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
if cfg.get("edit_work"):
    open("work.txt", "w").write("edited-" + str(cfg.get("x")) + "\n")
if cfg.get("edit_other"):
    open("other.txt", "w").write("unauthorized edit\n")
if cfg.get("loud"):
    for i in range(5000):
        print("filler output line", i)
PY
exec python3 eval.py "$AGENTSPACE_TRIAL_CONFIG"
EOF
chmod +x run_case.sh
printf 'original work\n' > work.txt
printf 'keep other\n' > other.txt
git add eval.py run_case.sh work.txt other.txt
git -c user.name=t -c user.email=t@t commit -qm "add trial harness"

fill_exp() {
  local pkg="$1" pid="$2"
  python3 - "$pkg" "$pid" <<'PY'
import sys, datetime
from pathlib import Path
pkg, pid = Path(sys.argv[1]), sys.argv[2]
date = datetime.date.today().isoformat()
(pkg / "plan.md").write_text(f"""---
schema: agentspace.plan/v2
kind: exp-plan
id: {pid}
created: {date}
---

# plan:{pid} — trial loop

## Goal

Optimize score.

## Context

Toy score harness.

## Scope

### In scope

- Score optimization trials.

### Out of scope

- Evaluator changes.

## Constraints

- eval.py locked.

## Question

Which x maximizes score?

## Hypotheses

| ID | Hypothesis | Falsification |
| --- | --- | --- |
| H1 | Larger x raises score | score does not increase |

## Experiment design

Run-trial on config x with seeds.

## Decision rules

| Outcome | Criterion | Action |
| --- | --- | --- |
| adopt | CI above threshold | adopt |

## Budget and stop conditions

Envelope capped.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | Trials recorded | runs.jsonl |

## References

- None.
""")
(pkg / "progress.md").write_text((pkg / "progress.md").read_text().replace("- Not started.", "- Running trials."))
PY
}

write_research_plan() {
  local pkg="$1" pid="$2" slug_title="$3"
  python3 - "$pkg" "$pid" "$slug_title" <<'PY'
import sys, datetime
from pathlib import Path
pkg, pid, title = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
date = datetime.date.today().isoformat()
(pkg / "plan.md").write_text(f"""---
schema: agentspace.plan/v2
kind: research-plan
id: {pid}
created: {date}
---

# plan:{pid} — {title}

## Goal

Validate run-trial mechanics.

## Context

Test envelope.

## Scope

### In scope

- Trial execution tests.

### Out of scope

- Push.

## Constraints

- Keep eval.py fixed.

## Autonomy envelope

Trials capped by envelope.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | Trials recorded | runs.jsonl |

## References

- None.
""")
(pkg / "progress.md").write_text((pkg / "progress.md").read_text().replace("- Not started.", "- Running."))
PY
}

bash "$WS/scripts/new-plan.sh" "trial research envelope" --kind research >/dev/null
RID="$(ls "$WS/plan" | grep -E '^[0-9]+-' | sort | head -1 | cut -d- -f1)"
RPKG="$WS/plan/$(ls "$WS/plan" | grep "^${RID}-" | head -1)"
write_research_plan "$RPKG" "$RID" "trial research"
bash "$WS/scripts/start-plan.sh" "$RID" >/dev/null
python3 "$WS/scripts/as.py" envelope-init "$RID" --max-trials 30 --per-trial-timeout-s 2 --allowed-path work.txt \
  --eval-surface eval.py,run_case.sh --workdir "$P" --eval-command "bash run_case.sh" \
  --primary-metric score --direction higher --min-seeds 2 --min-delta 0.5 >/dev/null

EJSON="$(python3 "$WS/scripts/as.py" research-new-child "$RID" --kind exp --title "score arm trials" --goal "maximize score under fixed eval" --json)"
EID="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["plan_id"])' "$EJSON")"
EPKG="$WS/$(cd "$WS" && python3 scripts/plan_index.py find "$EID")"

used_trials() {
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["usage"]["trials_used"])' "$RPKG/content/config/envelope.json"
}
last_status() {
  python3 -c 'import json,sys; lines=[l for l in open(sys.argv[1]) if l.strip()]; print(json.loads(lines[-1])["status"])' "$EPKG/runs.jsonl"
}

echo "== 1. keep/discard auto status and code rollback =="
R1_OUT="$(python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":10,"edit_work":true}' --seed 1 --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["status"]=="keep" and abs(d["value"]-10.0)<1e-9, d' "$R1_OUT"
grep -q 'edited-10' work.txt || fail "keep trial did not keep allowed edit"

R2_OUT="$(python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":5,"edit_work":true}' --seed 1 --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["status"]=="discard", d' "$R2_OUT"
grep -q 'edited-10' work.txt || fail "discard trial did not roll back work.txt to pre-trial content"

python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"mode":"crash","edit_work":true}' --seed 1 >/dev/null
[ "$(last_status)" = "crash" ] || fail "crash run not recorded crash"
grep -q 'edited-10' work.txt || fail "crash trial left edited work.txt behind"
assert_contains "$EPKG/progress.md" "| crash |"
assert_ok python3 "$WS/scripts/plan-check.py" validate "$WS" "$EPKG"

echo "== 2. canonical dedup refuses failed configs and duplicate seeds =="
BEFORE_T="$(used_trials)"
BEFORE_CALLS="$(wc -l < .eval_calls | tr -d ' ')"
assert_fails python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"mode":"crash","edit_work":true}' --seed 77
[ "$(used_trials)" = "$BEFORE_T" ] || fail "duplicate failed config charged budget"
[ "$(wc -l < .eval_calls | tr -d ' ')" = "$BEFORE_CALLS" ] || fail "duplicate failed config invoked evaluator"

python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":1,"y":2}' --seed 9 >/dev/null
T_A="$(used_trials)"
assert_fails python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"y": 2, "x": 1}' --seed 9
[ "$(used_trials)" = "$T_A" ] || fail "reordered JSON keys bypassed canonical config dedup"
python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"y":2,"x":1}' --seed 10 >/dev/null
[ "$(used_trials)" = "$((T_A + 1))" ] || fail "new seed replication was wrongly refused"

echo "== 3. timeout, missing metric, self-tamper and disallowed edits =="
python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"mode":"timeout"}' --seed 1 >/dev/null
[ "$(last_status)" = "timeout" ] || fail "timeout run not marked timeout"
python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"mode":"nometric"}' --seed 1 >/dev/null
[ "$(last_status)" = "invalid" ] || fail "missing metric run not marked invalid"

EVAL_SHA_BEFORE="$(shasum -a 256 eval.py | cut -d' ' -f1)"
T_TAMPER_OUT="$(python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"mode":"tamper_self","x":999}' --seed 1 --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["status"]=="invalid", d' "$T_TAMPER_OUT"
python3 - "$EPKG/runs.jsonl" <<'PY'
import json, sys
last = [json.loads(l) for l in open(sys.argv[1]) if l.strip()][-1]
assert last["status"] == "invalid" and last.get("tamper_detected") is True, last
assert "score" not in last.get("metrics", {}), last
PY
EVAL_SHA_AFTER="$(shasum -a 256 eval.py | cut -d' ' -f1)"
[ "$EVAL_SHA_BEFORE" = "$EVAL_SHA_AFTER" ] || fail "tampered eval.py not restored to pinned sha256"

printf '\n# external tamper\n' >> eval.py
T_PRE="$(used_trials)"
C_PRE="$(wc -l < .eval_calls | tr -d ' ')"
python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":4321}' --seed 1 --json >/dev/null
[ "$(last_status)" = "invalid" ] || fail "pre-run tamper did not record invalid"
[ "$(used_trials)" = "$((T_PRE + 1))" ] || fail "pre-run tamper trial did not charge budget"
[ "$(wc -l < .eval_calls | tr -d ' ')" = "$C_PRE" ] || fail "evaluator ran despite pre-run tamper"
[ "$(shasum -a 256 eval.py | cut -d' ' -f1)" = "$EVAL_SHA_BEFORE" ] || fail "pre-run tamper did not restore eval.py"
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"]=="running", e["status"]' "$RPKG/content/config/envelope.json"

python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":50,"edit_work":true,"edit_other":true}' --seed 2 --json >/dev/null
[ "$(last_status)" = "keep" ] || fail "x=50 expected keep"
grep -q 'keep other' other.txt || fail "non-allowed other.txt edit not reverted"
grep -q 'edited-50' work.txt || fail "allowed work.txt edit missing on keep"

LOUD_OUT="$(python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":60,"loud":true}' --seed 1 --json)"
[ "${#LOUD_OUT}" -lt 400 ] || fail "run-trial stdout too large (log leaked to context): ${#LOUD_OUT}"
assert_output_not_contains "$LOUD_OUT" "filler output line"
RUN_LOG="$(python3 -c 'import json,sys; lines=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]; print(lines[-1]["artifacts"][0]["path"])' "$EPKG/runs.jsonl")"
grep -q 'filler output line 4999' "$WS/$RUN_LOG" || fail "run.log missing redirected output"

python3 - "$EPKG/runs.jsonl" <<'PY'
import json, sys
rec = {"run_id": "R88", "status": "keep", "config_hash": "deadbeefholdout", "config_canon_hash": "deadbeefholdout", "metrics": {"score": 9999}, "holdout": True}
with open(sys.argv[1], "a", encoding="utf-8") as fh:
    fh.write(json.dumps(rec) + "\n")
PY
python3 "$WS/scripts/as.py" run-trial "$EID" --config-json '{"x":70}' --seed 3 >/dev/null
CD_JSON="$(python3 "$WS/scripts/as.py" check-decision "$EID" --baseline R1 --envelope --json)"
python3 - "$CD_JSON" "$EPKG/runs.jsonl" <<'PY'
import json, sys
out = json.loads(sys.argv[1])
raw = [json.loads(l) for l in open(sys.argv[2]) if l.strip()]
hold_ids = {r["run_id"] for r in raw if r.get("holdout")}
assert hold_ids and not (hold_ids & set(out["candidate_run_ids"])), (hold_ids, out["candidate_run_ids"])
assert out["min_seeds"] == 2, out
PY

echo "== 4. unrecoverable eval_surface stops envelope =="
printf 'untracked-eval' > untracked_eval.py
bash "$WS/scripts/new-plan.sh" "unrecoverable surface test" --kind research >/dev/null
R4="$(ls "$WS/plan" | grep -E '^[0-9]+-' | sort | tail -1 | cut -d- -f1)"
R4PKG="$WS/plan/$(ls "$WS/plan" | grep "^${R4}-" | head -1)"
write_research_plan "$R4PKG" "$R4" "surface test"
bash "$WS/scripts/start-plan.sh" "$R4" >/dev/null
python3 "$WS/scripts/as.py" envelope-init "$R4" --max-trials 5 --workdir "$P" --eval-surface untracked_eval.py --eval-command "python3 eval.py --config {config}" --primary-metric score >/dev/null
C4_JSON="$(python3 "$WS/scripts/as.py" research-new-child "$R4" --kind exp --title "untracked surface child" --goal "test untracked tamper" --json)"
C4="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["plan_id"])' "$C4_JSON")"
printf 'modified untracked evaluator' > untracked_eval.py
set +e
python3 "$WS/scripts/as.py" run-trial "$C4" --config-json '{"x":777}' --seed 1 >"$SB/u.out" 2>"$SB/u.err"
URC=$?
set -e
[ "$URC" -eq 2 ] || fail "unrecoverable eval_surface expected exit 2, got $URC"
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"]=="stopped:eval_surface_unrecoverable", e["status"]' "$R4PKG/content/config/envelope.json"

echo "== 5. check-decision grouping and paired confidence intervals =="
bash "$WS/scripts/new-plan.sh" "paired stats exp" --kind exp >/dev/null
PID="$(ls "$WS/plan" | grep -E '^[0-9]+-' | sort | tail -1 | cut -d- -f1)"
PPKG="$WS/plan/$(ls "$WS/plan" | grep "^${PID}-" | head -1)"
fill_exp "$PPKG" "$PID"
bash "$WS/scripts/start-plan.sh" "$PID" >/dev/null

rec() {
  python3 "$WS/scripts/as.py" record-run "$PID" --status keep --metrics "{\"score\":$3}" --primary-metric score --seed "$2" --config "$1" --note "synthetic stat run" >/dev/null
}
last_rid() {
  python3 -c 'import json,sys; print([json.loads(l)["run_id"] for l in open(sys.argv[1]) if l.strip()][-1])' "$PPKG/runs.jsonl"
}
rec '{"arm":"base"}' 11 100.0
BASE_RID="$(last_rid)"
rec '{"arm":"base"}' 12 101.0
rec '{"arm":"base"}' 13 99.0

rec '{"arm":"good"}' 11 105.5
GOOD_FIRST="$(last_rid)"
rec '{"arm":"good"}' 12 107.5
rec '{"arm":"good"}' 13 105.0

rec '{"arm":"noisy"}' 11 101.0
NOISY_FIRST="$(last_rid)"
rec '{"arm":"noisy"}' 12 103.0
rec '{"arm":"noisy"}' 13 98.0

rec '{"arm":"bad"}' 11 90.0
BAD_FIRST="$(last_rid)"
rec '{"arm":"bad"}' 12 91.0
rec '{"arm":"bad"}' 13 89.0

rec '{"arm":"two"}' 11 130.0
TWO_FIRST="$(last_rid)"
rec '{"arm":"two"}' 12 131.0

python3 - "$WS" "$PID" "$BASE_RID" "$GOOD_FIRST" "$NOISY_FIRST" "$BAD_FIRST" "$TWO_FIRST" <<'PY'
import json, subprocess, sys
ws, pid, base, good, noisy, bad, two = sys.argv[1:8]
def cd(*extra):
    p = subprocess.run(["python3", f"{ws}/scripts/as.py", "check-decision", pid, "--baseline", base, "--json", *extra], capture_output=True, text=True)
    assert p.returncode == 0, p.stderr
    return json.loads(p.stdout)

g = cd("--candidate", good, "--paired", "--min-seeds", "3", "--min-delta", "2", "--metric", "score", "--direction", "higher")
assert g["verdict"] == "adopt" and g["mode"] == "paired-by-seed", g
assert g["ci_low"] > 2.0 and g["ci_high"] > g["ci_low"], g
assert len(g["groups"]) == 1 and len(g["candidate_run_ids"]) == 3 and good in g["candidate_run_ids"], g

n = cd("--candidate", noisy, "--paired", "--min-seeds", "3", "--min-delta", "2", "--metric", "score", "--direction", "higher")
assert n["verdict"] == "inconclusive", n

b = cd("--candidate", bad, "--paired", "--min-seeds", "3", "--min-delta", "2", "--metric", "score", "--direction", "higher")
assert b["verdict"] == "reject", b

t = cd("--candidate", two, "--paired", "--min-seeds", "3", "--min-delta", "0.1", "--metric", "score", "--direction", "higher")
assert t["verdict"] == "inconclusive", t
t_def = cd("--candidate", two, "--paired", "--metric", "score", "--direction", "higher")
assert t_def["min_seeds"] == 3 and t_def["verdict"] == "inconclusive", t_def

allg = cd("--paired", "--min-delta", "2", "--metric", "score", "--direction", "higher")
assert len(allg["groups"]) == 4, (len(allg["groups"]), [x["group_key"] for x in allg["groups"]])
leg = cd("--metric", "score", "--direction", "higher")
assert "verdict" in leg and leg["mode"] == "legacy-unpaired", leg
PY

git -C "$WS" add -A >/dev/null 2>&1 || true
git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "final milestone" >/dev/null 2>&1 || true
bash "$WS/scripts/doctor.sh" >/dev/null || { bash "$WS/scripts/doctor.sh" | grep issue; fail "doctor not clean at end of t70"; }
echo "PASS: t70 run-trial and paired check-decision"
