#!/usr/bin/env bash
# t69: flat plan layout + research-plan budget envelope + exclusive child ownership
# + hard interrupts (machine failure reports only, never repairs host) + migration.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t69)"
P="$SB"
WS="$P/AGENTSPACE"
cd "$P"

[ ! -d "$WS/plan/todo" ] && [ ! -d "$WS/plan/done" ] || fail "fresh workspace must not create plan/todo or plan/done"

python3 - "$WS" <<'PY'
import sys
from pathlib import Path
ws = Path(sys.argv[1])
# column order in index.md contract
t = (ws / "plan" / "index.md").read_text()
assert "| ID | Kind | Parent | Plan | Status | Created | Completed | Result | Contract | Link |" in t
PY

fill_dev() {
  local pkg="$1" pid="$2" title="$3"
  python3 - "$pkg" "$pid" "$title" <<'PY'
import sys, datetime
from pathlib import Path
pkg, pid, title = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
date = datetime.date.today().isoformat()
(pkg / "plan.md").write_text(f"""---
schema: agentspace.plan/v2
kind: dev-plan
id: {pid}
created: {date}
---

# plan:{pid} — {title}

## Goal

Deliver {title}.

## Context

Bounded development task.

## Scope

### In scope

- Implement target file.

### Out of scope

- Unrelated modules.

## Constraints

- Stdlib only.

## Change surface

- target.txt

## Approach

Edit and verify target.txt.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | Target file written | test -s target.txt |

## References

- None.
""")
(pkg / "progress.md").write_text(f"""---
schema: agentspace.progress/v2
plan: {pid}
status: todo
updated: {date}
---

# Progress

## Current state

- Ready.

## Tasks

- [ ] T01 [AC-1] Write target.txt

## Blockers and open questions

- None.

## Proposed contract changes

- None.

## Verification

| AC | Check | Result | Evidence |
| --- | --- | --- | --- |
| AC-1 | test -s target.txt | pending | - |

## Related iterations

- None.

## Outcome

- Pending.

## Log

- {date} created
""")
PY
}

fill_research() {
  local pkg="$1" pid="$2"
  python3 - "$pkg" "$pid" <<'PY'
import sys, datetime
from pathlib import Path
pkg, pid = Path(sys.argv[1]), sys.argv[2]
date = datetime.date.today().isoformat()
(pkg / "plan.md").write_text(f"""---
schema: agentspace.plan/v2
kind: research-plan
id: {pid}
created: {date}
---

# plan:{pid} — optimize score target

## Goal

Optimize score to at least 9.0 within envelope budgets.

## Context

Toy framework in host workdir.

## Scope

### In scope

- Child experiments and framework fixes.

### Out of scope

- Editing eval.py or git push.

## Constraints

- Same eval.py hash; no push to remotes.

## Autonomy envelope

Budgeted trials and child plans; hard interrupts on budget, machine failure (report only), tamper, permission boundary or user STOP.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | Child experiments executed under envelope | runs.jsonl and child terminal states |

## References

- None.
""")
p = (pkg / "progress.md").read_text().replace("- Not started.", "- Envelope orchestration running.")
(pkg / "progress.md").write_text(p)
PY
}

echo "== 1. flat dev lifecycle: path never moves, index is truth =="
bash "$WS/scripts/new-plan.sh" "bounded dev task" --kind dev >/dev/null
DID=0001
DPKG="$(dirname "$(ls -d "$WS"/plan/${DID}-*/plan.md)")"
[ -d "$DPKG" ] || fail "flat package missing: $DPKG"
fill_dev "$DPKG" "$DID" "bounded dev task"
bash "$WS/scripts/start-plan.sh" "$DID" >/dev/null
grep -qx 'status: active' "$DPKG/progress.md" || fail "progress not active"
assert_contains "$WS/plan/index.md" "| active |"
bash "$WS/scripts/new-iteration.sh" "$DID" "first step" >/dev/null
assert_contains "$DPKG/progress.md" "(../../iterations/iteration_"
python3 - "$WS" <<'PY'
import sys
from pathlib import Path
readme = next((Path(sys.argv[1]) / "iterations").glob("iteration_*/readme.md"))
readme.write_text(readme.read_text().replace("<!-- metrics / conclusion; required before closing the iteration -->", "step done"))
PY
bash "$WS/scripts/close-iteration.sh" 0001 "done" >/dev/null
python3 - "$DPKG/progress.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text().replace("- [ ] T01", "- [x] T01").replace("| AC-1 | test -s target.txt | pending | - |", "| AC-1 | test -s target.txt | pass | README |").replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Shipped."))
PY
bash "$WS/scripts/complete-plan.sh" "$DID" done "shipped dev" >/dev/null
[ -d "$DPKG" ] || fail "package directory moved on completion"
assert_contains "$WS/plan.md" "## Done (last 10)"
grep -F "plan/$DID-" "$WS/plan.md" >/dev/null || fail "root plan.md tree view missing done link"
assert_ok bash "$WS/scripts/doctor.sh"

# stale tree view detected and --fix restores
printf '\nmanual junk\n' >> "$WS/plan.md"
assert_fails bash "$WS/scripts/doctor.sh"
bash "$WS/scripts/doctor.sh" --fix >/dev/null 2>&1 || true
git -C "$WS" add -A && { git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "fix: restore plan view" >/dev/null || true; }
assert_ok bash "$WS/scripts/doctor.sh"

# index Status mismatch with progress is reported
python3 - "$WS" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
import plan_index
_, rows, order = plan_index.read_index(Path(sys.argv[1]))
rows["0001"]["Status"] = "active"
plan_index.write_index(Path(sys.argv[1]), rows, order)
PY
assert_fails bash "$WS/scripts/doctor.sh"
bash "$WS/scripts/doctor.sh" --fix >/dev/null 2>&1 || true
python3 - "$WS" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "scripts"))
import plan_index
root = Path(sys.argv[1])
_, rows, order = plan_index.read_index(root)
pkg = plan_index.find_pkg(root, "0001")
rows["0001"]["Status"] = plan_index.progress_status(pkg)
plan_index.write_index(root, rows, order)
plan_index.rebuild_plan_view(root)
PY
git -C "$WS" add -A && { git -C "$WS" -c user.name=t -c user.email=t@t commit -qm "fix: restore index status" >/dev/null || true; }
assert_ok bash "$WS/scripts/doctor.sh"

echo "== 2. research-plan envelope, exclusive child ownership =="
cat > "$P/eval.py" <<'EOF'
import json, sys
cfg = json.load(open(sys.argv[sys.argv.index("--config") + 1]))
x = cfg.get("x", 0)
if x >= 100:
    print("simulated crash", flush=True)
    sys.exit(7)
print(f"score: {10 - abs(x - 3):.4f}", flush=True)
EOF
printf 'before\n' > "$P/work.txt"
git -C "$P" add eval.py work.txt
git -C "$P" -c user.name=test -c user.email=test@test commit -qm "add eval surface" >/dev/null

bash "$WS/scripts/new-plan.sh" "long horizon research" --kind research >/dev/null
RID=0002
RPKG="$(dirname "$(ls -d "$WS"/plan/${RID}-*/plan.md)")"
fill_research "$RPKG" "$RID"
bash "$WS/scripts/start-plan.sh" "$RID" >/dev/null

# new-iteration directly on research-plan forbidden
assert_fails bash "$WS/scripts/new-iteration.sh" "$RID" "direct code work"
# nested research-plan as child forbidden
assert_fails env AS_RESEARCH_TOKEN="dummy" bash "$WS/scripts/new-plan.sh" "nested research" --kind research --parent "$RID"

ENVELOPE_JSON="$(python3 "$WS/scripts/as.py" envelope-init "$RID" --max-trials 6 --max-child-plans 4 --per-trial-timeout-s 5 --allowed-path work.txt --eval-surface eval.py --workdir "$P" --eval-command "python3 eval.py --config {config}" --primary-metric score --direction higher --json)"
TOKEN="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["owner_token"])' "$ENVELOPE_JSON")"
[ -n "$TOKEN" ] || fail "envelope-init returned no owner_token"
assert_contains "$RPKG/content_index.md" "content/config/envelope.json"
assert_contains "$RPKG/content_index.md" "content/runs/"

# envelope-init idempotent keeps token
E2="$(python3 "$WS/scripts/as.py" envelope-init "$RID" --max-trials 99 --json)"
TOKEN2="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["owner_token"])' "$E2")"
[ "$TOKEN" = "$TOKEN2" ] || fail "idempotent envelope-init rotated owner_token"

C_OUT="$(python3 "$WS/scripts/as.py" research-new-child "$RID" --kind exp --title "test x values" --goal "find x with high score" --json)"
CID="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["plan_id"])' "$C_OUT")"
[ "$(python3 "$WS/scripts/plan_index.py" get "$CID" Parent)" = "$RID" ] || fail "child Parent not set to research id"
CPKG="$WS/$(cd "$WS" && python3 scripts/plan_index.py find "$CID")"
grep -q '^parent:' "$CPKG/plan.md" && fail "child plan.md frontmatter must stay pure (no parent key)" || true
assert_contains "$RPKG/progress.md" "## Child plans"
assert_ok python3 "$WS/scripts/plan_index.py" verify

# external lifecycle calls on child refused
assert_fails bash "$WS/scripts/complete-plan.sh" "$CID" done "external close"
assert_fails bash "$WS/scripts/new-iteration.sh" "$CID" "external iteration"
printf "new goal\n" > "$SB/section.txt"
assert_fails bash "$WS/scripts/revise-plan.sh" "$CID" --section Goal --instruction x --content-file "$SB/section.txt"
assert_fails bash "$WS/scripts/add-plan-doc.sh" "$CID" research
assert_fails python3 "$WS/scripts/as.py" record-run "$CID" --status keep --metrics '{"score":99}' --primary-metric score --note forged
assert_fails bash "$WS/scripts/complete-plan.sh" "$CID" done "wrong token" --by-research "$RID" --owner-token deadbeef
assert_fails bash "$WS/scripts/complete-plan.sh" "$CID" done "manual while running" --manual-takeover

# research-iterate / research-close-iteration only via parent
IT_OUT="$(python3 "$WS/scripts/as.py" research-iterate "$CID" "child iteration")"
assert_contains "$CPKG/progress.md" "iteration_"
ITER_ID="$(python3 -c 'import sys; print(sys.argv[1])' "$(ls "$WS/iterations" | grep '^iteration_' | sort | tail -1 | sed 's/iteration_//')")"
assert_fails bash "$WS/scripts/close-iteration.sh" "$ITER_ID" "external close iter"
python3 - "$WS/iterations/iteration_${ITER_ID}/readme.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text().replace("<!-- metrics / conclusion; required before closing the iteration -->", "iteration tested"))
PY
assert_ok python3 "$WS/scripts/as.py" research-close-iteration "$ITER_ID" "iteration tested" >/dev/null

# hook denies tool edits on child plan.md and envelope.json
H_OUT="$(python3 "$REPO/hooks/agentspace_hook.py" pre-tool-use <<EOF 2>&1 || true
{"tool_name":"Write","cwd":"$P","tool_input":{"file_path":"$RPKG/content/config/envelope.json","content":"{}"}}
EOF
)"
python3 "$REPO/hooks/agentspace_hook.py" pre-tool-use > /dev/null 2>&1 <<EOF && fail "hook allowed direct envelope.json edit"
{"tool_name":"Write","cwd":"$P","tool_input":{"file_path":"$RPKG/content/config/envelope.json","content":"{}"}}
EOF
python3 "$REPO/hooks/agentspace_hook.py" pre-tool-use > /dev/null 2>&1 <<EOF && fail "hook allowed child plan.md edit"
{"tool_name":"Edit","cwd":"$P","tool_input":{"file_path":"$CPKG/plan.md","old_string":"a","new_string":"b"}}
EOF
CARD="$(python3 "$REPO/hooks/agentspace_hook.py" session-start <<EOF
{"source":"startup","cwd":"$P"}
EOF
)"
assert_output_contains "$CARD" "Envelope: status=running"
assert_output_contains "$CARD" "research-plan"

# trials run via run-trial
python3 "$WS/scripts/as.py" run-trial "$CID" --config-json '{"x":0}' --seed 1 --question "x=0" >/dev/null
python3 "$WS/scripts/as.py" run-trial "$CID" --config-json '{"x":2}' --seed 1 --question "x=2" >/dev/null
python3 "$WS/scripts/as.py" run-trial "$CID" --config-json '{"x":500}' --seed 1 --question "crash case" >/dev/null
assert_contains "$CPKG/runs.jsonl" '"status":"crash"'
assert_contains "$CPKG/runs.jsonl" '"status":"keep"'
[ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["usage"]["trials_used"])' "$RPKG/content/config/envelope.json")" = "3" ] || fail "trials_used mismatch"

# close child through parent requires report and rounds -> fill valid report
python3 - "$CPKG/report.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text()
repls = [
    ("<!-- Answer the experiment question first. -->", "Explored x values; x=2 gave best score 9.0."),
    ("<!-- State supported, rejected or inconclusive for every hypothesis. -->", "H1 inconclusive pending more seeds."),
    ("<!-- Compare observed metrics with the thresholds fixed in the plan contract. -->", "Best observed score 9.0 vs target 9.5."),
    ("<!-- Evidence for every acceptance criterion in the plan contract. -->", "AC-1 runs in runs.jsonl R1-R3."),
    ("<!-- Exact commands or checks and their observed results. -->", "run-trial recorded 3 trials."),
    ("<!-- Validity limits, uncertainty and follow-up plan IDs. Write \"- None.\" when none remain. -->", "- None."),
]
for a, b in repls:
    t = t.replace(a, b)
p.write_text(t)
PY
python3 - "$CPKG/progress.md" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text()
t = t.replace("| AC | Check | Result | Evidence |\n| --- | --- | --- | --- |\n", "| AC | Check | Result | Evidence |\n| --- | --- | --- | --- |\n| AC-1 | runs recorded | pass | runs.jsonl R1 |\n")
# remove default template AC-1 pending row if duplicated
t = t.replace("| AC-1 | runs recorded | pass | runs.jsonl R1 |\n| AC-1 | runs recorded | pass | runs.jsonl R1 |", "| AC-1 | runs recorded | pass | runs.jsonl R1 |")
t = t.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- Explored initial configs.")
p.write_text(t)
PY
assert_ok python3 "$WS/scripts/as.py" research-complete-child "$CID" done "completed first child"
[ "$(python3 "$WS/scripts/plan_index.py" get "$CID" Status)" = "done" ] || fail "index Status not done for child"
assert_ok bash "$WS/scripts/doctor.sh"

echo "== 3. child cap hard interrupt and envelope resume =="
# max_child_plans currently 4 -> create 2nd child, then fill 3rd/4th via new-plan? Test cap cleanly on a fresh research envelope
bash "$WS/scripts/new-plan.sh" "cap test research" --kind research >/dev/null
R2="$(ls "$WS/plan" | grep -E "^[0-9]+-" | sort | tail -1 | cut -d- -f1)"
R2PKG="$(dirname "$(ls -d "$WS"/plan/${R2}-*/plan.md)")"
fill_research "$R2PKG" "$R2"
bash "$WS/scripts/start-plan.sh" "$R2" >/dev/null
python3 "$WS/scripts/as.py" envelope-init "$R2" --max-trials 3 --max-child-plans 1 --workdir "$P" --eval-surface eval.py --eval-command "python3 eval.py --config {config}" >/dev/null
python3 "$WS/scripts/as.py" research-new-child "$R2" --kind dev --title "build helper module" --goal "add helper module" --accept "helper created" --json >/dev/null
CH1="$(ls "$WS/plan" | grep -E "^[0-9]+-" | sort | tail -1 | cut -d- -f1)"
# second child triggers child_plans hard stop (exit 2)
set +e
python3 "$WS/scripts/as.py" research-new-child "$R2" --kind exp --title "second child" --goal "another goal" >"$SB/cap.out" 2>"$SB/cap.err"
RC=$?
set -e
[ "$RC" -eq 2 ] || fail "expected exit 2 on child cap, got $RC"
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"] == "stopped:budget_child_plans", e["status"]' "$R2PKG/content/config/envelope.json"

# child ops blocked while stopped without --manual-takeover; allowed with --manual-takeover when draft done? child is active dev -> test start/plan ops via check-owner
assert_fails python3 "$WS/scripts/research_lib.py" check-owner "$CH1" --op new-iteration
assert_ok python3 "$WS/scripts/research_lib.py" check-owner "$CH1" --manual-takeover --op new-iteration

# user STOP marker stops even non-cap envelope (RID 0002 still running)
touch "$RPKG/content/runs/STOP"
set +e
python3 "$WS/scripts/as.py" envelope-check "$RID" >"$SB/stop.out" 2>"$SB/stop.err"
SRC=$?
set -e
[ "$SRC" -eq 2 ] || fail "STOP marker expected exit 2, got $SRC"
rm -f "$RPKG/content/runs/STOP"
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"] == "stopped:user_stop", e["status"]' "$RPKG/content/config/envelope.json"
# resume user-stopped envelope with raised trial budget
assert_ok python3 "$WS/scripts/as.py" envelope-resume "$RID" --max-trials 30 --reason "user extends trials" >/dev/null
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"] == "running", e["status"]' "$RPKG/content/config/envelope.json"

# seal tamper refused without overwriting tampered seal
python3 - "$RPKG/content/config/envelope.json" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text().replace('"max_delta": 0.0', '"max_delta": 0.0')
import json
d = json.loads(s)
d["limits"]["min_delta"] = 12345.0
p.write_text(json.dumps(d, indent=2))
PY
assert_fails python3 "$WS/scripts/as.py" envelope-check "$RID"
# explicit resume re-approves
assert_ok python3 "$WS/scripts/as.py" envelope-resume "$RID" --reason "reviewed edit" >/dev/null
assert_ok python3 "$WS/scripts/as.py" envelope-check "$RID"

echo "== 4. machine failure: report only, zero host repair, container rules =="
mkdir -p "$SB/fakebin"
for cmd in reboot shutdown poweroff halt systemctl launchctl mount sysctl; do
  cat > "$SB/fakebin/$cmd" <<EOF
#!/usr/bin/env bash
echo "$cmd \$@" >> "$SB/host_repair_called.log"
exit 0
EOF
  chmod +x "$SB/fakebin/$cmd"
done

cat > "$P/probe.sh" <<'EOF'
#!/usr/bin/env bash
[ ! -f "$1" ]
EOF
chmod +x "$P/probe.sh"
bash "$WS/scripts/new-plan.sh" "machine probe research" --kind research >/dev/null
R3="$(ls "$WS/plan" | grep -E "^[0-9]+-" | sort | tail -1 | cut -d- -f1)"
R3PKG="$(dirname "$(ls -d "$WS"/plan/${R3}-*/plan.md)")"
fill_research "$R3PKG" "$R3"
bash "$WS/scripts/start-plan.sh" "$R3" >/dev/null
# init rejects host repair command in container_restart_command
assert_fails python3 "$WS/scripts/as.py" envelope-init "$R3" --workdir "$P" --eval-surface eval.py --container-mode --allow-container-restart --container-restart-command "reboot"
assert_fails python3 "$WS/scripts/as.py" envelope-init "$R3" --workdir "$P" --eval-surface eval.py --container-mode --allow-container-restart --container-restart-command "systemctl restart sshd"

python3 "$WS/scripts/as.py" envelope-init "$R3" --max-trials 10 --workdir "$P" --eval-surface eval.py --eval-command "python3 eval.py --config {config}" --probe-command "bash probe.sh fail.flag" --container-mode --allow-container-restart --container-restart-command "touch $SB/should_not_touch_outside_container" >/dev/null
python3 "$WS/scripts/as.py" envelope-check "$R3" >/dev/null
touch "$P/fail.flag"
set +e
OUT="$(PATH="$SB/fakebin:$PATH" env -u container -u KUBERNETES_SERVICE_HOST python3 "$WS/scripts/as.py" envelope-check "$R3" 2>&1)"
MRC=$?
set -e
[ "$MRC" -eq 3 ] || fail "expected exit 3 for machine_unhealthy, got $MRC ($OUT)"
assert_output_contains "$OUT" "host self-repair is forbidden"
[ ! -e "$SB/host_repair_called.log" ] || fail "a host repair command was invoked: $(cat "$SB/host_repair_called.log")"
# container restart command not executed on non-container host (skip if test runner itself runs in a container)
if [ ! -e /.dockerenv ] && [ ! -e /run/.containerenv ]; then
  [ ! -e "$SB/should_not_touch_outside_container" ] || fail "container restart executed outside a container!"
fi
# stopped envelope blocks run-trial on its children
C_R3="$(python3 "$WS/scripts/as.py" list-plans --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next((p["id"] for p in d["plans"] if p["parent"]=="0006"), ""))')"
python3 -c 'import json,sys; e=json.load(open(sys.argv[1])); assert e["status"] == "stopped:machine_unhealthy"' "$R3PKG/content/config/envelope.json"

# explicit container mode + simulated container marker executes configured safe container command
rm -f "$P/fail.flag"
bash "$WS/scripts/new-plan.sh" "container restart research" --kind research >/dev/null
R4="$(ls "$WS/plan" | grep -E "^[0-9]+-" | sort | tail -1 | cut -d- -f1)"
R4PKG="$(dirname "$(ls -d "$WS"/plan/${R4}-*/plan.md)")"
fill_research "$R4PKG" "$R4"
bash "$WS/scripts/start-plan.sh" "$R4" >/dev/null
python3 "$WS/scripts/as.py" envelope-init "$R4" --max-trials 5 --workdir "$P" --eval-surface eval.py --eval-command "python3 eval.py --config {config}" --probe-command "bash probe.sh fail.flag" --container-mode --allow-container-restart --container-restart-command "touch $SB/container_restart_ok" >/dev/null
touch "$P/fail.flag"
set +e
OUT2="$(env container=docker python3 "$WS/scripts/as.py" envelope-check "$R4" 2>&1)"
MRC2=$?
set -e
[ "$MRC2" -eq 3 ] || fail "container envelope-check expected rc 3, got $MRC2"
[ -f "$SB/container_restart_ok" ] || fail "container restart command not attempted in simulated container mode"
[ ! -e "$SB/host_repair_called.log" ] || fail "host repair touched even in container mode"
rm -f "$P/fail.flag"

echo "== 5. legacy layout migration (plan-flatten) idempotency & hash preservation =="
SB2="$(mktemp -d /tmp/as-test-t69-mig-XXXXXX)"
MIG="$SB2/fullhost"
mkdir -p "$MIG"
cp -R "$WS" "$MIG/AGENTSPACE"
rm -rf "$MIG/AGENTSPACE/.git" "$MIG/AGENTSPACE/.scripts.lock"
git -C "$MIG" init -q -b main
printf '/AGENTSPACE/\n' > "$MIG/.gitignore"
git -C "$MIG" -c user.name=t -c user.email=t@t add -A >/dev/null 2>&1
git -C "$MIG" -c user.name=t -c user.email=t@t commit -qm host >/dev/null 2>&1
cd "$MIG/AGENTSPACE"
git init -q . && git config user.name t && git config user.email t@t
# build legacy plan/todo and plan/done dirs by moving a done and an active package into them
mkdir -p plan/todo plan/done
mv plan/0001-* plan/done/
mv plan/0003-* plan/todo/ 2>/dev/null || mv plan/0002-* plan/todo/
python3 - "$PWD" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path("scripts").resolve()))
import plan_index
root = Path.cwd()
# rebuild legacy 9-col index and legacy links
rows = []
for d in sorted(root.glob("plan/[a-z]*/[0-9]*-*")):
    base = d.parent.name  # todo or done
    pid = d.name.split("-")[0]
    st = plan_index.progress_status(d)
    kind = plan_index.plan_kind(d)
    import hashlib
    h = hashlib.sha256((d / "plan.md").read_bytes()).hexdigest() if (d/"plan.md").exists() else "-"
    rows.append((pid, kind, d.name, st, "2026-12-20", "2026-12-20" if st=="done" else "-", "legacy row" if st=="done" else "-", h if st!="todo" else "-", f"{base}/{d.name}/plan.md"))
lines = [
    "# Plans full index", "", "> Every plan since project creation, maintained by scripts/ — do not edit it by hand.", "",
    "| ID | Kind | Plan | Status | Created | Completed | Result | Contract | Link |",
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
]
for r in rows:
    lines.append("| " + " | ".join(r) + " |")
(root / "plan/index.md").write_text("\n".join(lines) + "\n")
# root plan.md legacy tables with Todo view entry for active plan
open("plan.md", "w").write("# Plans\n\n## Todo\n\n| ID | Kind | Plan | Status | Created | Link |\n| --- | --- | --- | --- | --- | --- |\n\n## Done (last 10)\n\n| ID | Kind | Plan | Status | Result | Completed | Link |\n| --- | --- | --- | --- | --- | --- | --- |\n")
PY
# record pre-migration hashes
PRE_SHA="$(python3 - <<'PY'
import hashlib
from pathlib import Path
d = {}
for p in Path("plan").rglob("plan.md"):
    if p.parent.name.split("-")[0].isdigit():
        d[p.parent.name.split("-")[0]] = hashlib.sha256(p.read_bytes()).hexdigest()
for k in sorted(d):
    print(k, d[k])
PY
)"
assert_ok bash scripts/plan-flatten.sh >/dev/null
git add -A && git -c user.name=t -c user.email=t@t commit -qm "migrate flat layout" >/dev/null
[ ! -d plan/todo ] && [ ! -d plan/done ] || fail "legacy status dirs not removed"
POST_SHA="$(python3 - <<'PY'
import hashlib
from pathlib import Path
d = {}
for p in Path("plan").rglob("plan.md"):
    if p.parent.name.split("-")[0].isdigit():
        d[p.parent.name.split("-")[0]] = hashlib.sha256(p.read_bytes()).hexdigest()
for k in sorted(d):
    print(k, d[k])
PY
)"
[ "$PRE_SHA" = "$POST_SHA" ] || fail "plan.md contract hashes changed during migration"
assert_ok python3 scripts/plan_index.py verify
assert_ok bash scripts/doctor.sh
assert_ok bash scripts/doctor.sh
IDEMP="$(bash scripts/plan-flatten.sh)"
[ "$IDEMP" = "nothing" ] || fail "plan-flatten second run not idempotent: $IDEMP"

echo "PASS: t69 research-plan envelope, ownership, hard interrupts and flat layout"
