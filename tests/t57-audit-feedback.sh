#!/usr/bin/env bash
# t57: audit-feedback fix pack (v1.8.3) — doctor prints a snapshot header and
# groups dirty files by owner; the default external-ref scan ignores the
# gitignored data trees while --data-links aggregates absolute data symlinks;
# mode --list ignores blank/comment lines; complete-plan refuses while a linked
# iteration is in progress; base-plan and register-module print a commit hint.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t57)"
WS="$SB/AGENTSPACE"
cd "$WS"

# --- 1) snapshot header: clean vs dirty ------------------------------------
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "snapshot: HEAD "
assert_output_contains "$OUT" " clean · "
printf 'probe\n' > scratch.txt
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "snapshot: HEAD "
assert_output_contains "$OUT" "dirty 1 file(s)"
rm -f scratch.txt

# --- 2) dirty owner grouping ----------------------------------------------
OUT_PLAN="$(bash scripts/new-plan.sh "owner probe" --no-commit)"
PID="$(printf '%s' "$OUT_PLAN" | grep -o 'plan:[0-9]*' | head -1 | cut -d: -f2)"
[ -n "$PID" ] || fail "new-plan produced no id"
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_contains "$OUT" "dirty owners:"
assert_output_contains "$OUT" "plan:$PID"

# --- 3) data symlinks: pruned by default, aggregated by --data-links -------
RUN_REL="data/run1"
mkdir -p "$WS/$RUN_REL/source/checkpoints/iter_1"
ln -s "/workspace/sga_framework/AGENTSPACE/$RUN_REL/source/checkpoints/iter_1" \
  "$WS/$RUN_REL/staging_abs"
ln -s source/checkpoints/iter_1 "$WS/$RUN_REL/staging_rel"
OUT="$(bash scripts/doctor.sh 2>&1 || true)"
assert_output_not_contains "$OUT" "staging_abs"
assert_output_not_contains "$OUT" "/workspace/sga_framework"
OUT_DL="$(bash scripts/doctor.sh --data-links 2>&1 || true)"
assert_output_contains "$OUT_DL" "[22] data symlinks"
assert_output_contains "$OUT_DL" "1 absolute data symlink(s)"
assert_output_contains "$OUT_DL" "data: 1 link(s)"
assert_output_contains "$OUT_DL" "sample: $RUN_REL/staging_abs -> /workspace/sga_framework"
assert_output_not_contains "$OUT_DL" "staging_rel"
rm -rf "$WS/data"

# --- 4) mode --list ignores comments and blank lines -----------------------
printf '# managed by hand\n\n/workspace/example\n' > .agentspace-whitelist
OUT="$(bash scripts/mode.sh --list 2>&1)"
assert_output_contains "$OUT" "whitelist (1 entries):"
rm -f .agentspace-whitelist

# --- 5) complete-plan refuses while a linked iteration is in progress ------
make_plan_ready "$WS" "child gate probe" dev
CPID="$READY_PLAN_ID"
CPKG="$READY_PLAN_PKG"
bash scripts/start-plan.sh "$CPID" >/dev/null
OUT="$(bash scripts/new-iteration.sh "$CPID" "child gate iteration")"
IID="$(printf '%s' "$OUT" | grep -o 'iteration_[0-9]*' | head -1 | cut -d_ -f2)"
python3 - "$CPKG/progress.md" "$WS/iterations/iteration_$IID/readme.md" <<'EOF'
import sys
from pathlib import Path
progress, readme = Path(sys.argv[1]), Path(sys.argv[2])
s = progress.read_text().replace("- [ ] T01 [AC-1]", "- [x] T01 [AC-1]")
s = s.replace("| AC-1 | repository check | pending | - |", "| AC-1 | repository check | pass | child gate |")
s = s.replace("## Outcome\n\n- Pending.", "## Outcome\n\n- child gate")
progress.write_text(s)
r = readme.read_text().replace("<!-- metrics / conclusion; required before closing the iteration -->", "指标: child gate")
readme.write_text(r)
EOF
OUT_REFUSE="$(bash scripts/complete-plan.sh "$CPID" done "must refuse" 2>&1 || true)"
assert_output_contains "$OUT_REFUSE" "still has 1 iteration(s) in progress"
bash scripts/close-iteration.sh "$IID" "child gate closed" >/dev/null
OUT="$(bash scripts/complete-plan.sh "$CPID" done "child gate complete")"
assert_output_contains "$OUT" "ledger committed:"

# --- 6) register-module carries the milestone hint -------------------------
OUT="$(bash scripts/register-module.sh probe-mod "probe module")"
assert_output_contains "$OUT" "ledger committed:"
[ "$(git -C "$WS" log -1 --format=%s)" = "module: register probe-mod" ] || fail "register-module did not auto-commit"

rm -rf "$SB"
echo "PASS t57"
