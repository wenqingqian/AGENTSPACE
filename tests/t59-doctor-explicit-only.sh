#!/usr/bin/env bash
# t59: doctor is explicit-only (v1.9.1) — no daily path runs the script:
# status, mode --standalone and init never invoke it; the workspace AGENTS.md
# editions and the doctor skill say so. The marker replaces doctor.sh, so any
# invocation would be visible in the output.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t59)"
WS="$SB/AGENTSPACE"

# --- 1) a marker doctor must not be reached by status or mode --------------
cat > "$WS/scripts/doctor.sh" <<'EOF'
#!/usr/bin/env bash
echo AUTO-DOCTOR-RAN
exit 0
EOF
OUT="$(cd "$WS" && bash scripts/status.sh 2>&1)"
assert_output_not_contains "$OUT" "AUTO-DOCTOR-RAN"
assert_output_contains "$OUT" "doctor explicit"
OUT="$(cd "$WS" && bash scripts/mode.sh --standalone 2>&1)"
assert_output_not_contains "$OUT" "AUTO-DOCTOR-RAN"
assert_output_contains "$OUT" "doctor is explicit-only"

# --- 2) workspace AGENTS.md editions: no wrap-up doctor call ---------------
for f in "$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md" \
         "$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"; do
  assert_contains "$f" "Doctor is explicit-only: never automatic, including wrap-up"
  assert_contains "$f" "status does not run doctor"
  assert_not_contains "$f" "run \`scripts/doctor.sh\` (fix hard errors"
  assert_not_contains "$f" "scripts/doctor.sh\` after every wrap-up"
done

# --- 3) doctor skill: no wrap-up gate left ---------------------------------
assert_contains "$REPO/skills/agentspace-doctor/SKILL.md" "no automatic caller runs it"
assert_not_contains "$REPO/skills/agentspace-doctor/SKILL.md" "wrap-up gate"
assert_contains "$REPO/skills/agentspace-doctor/SKILL.zh-CN.md" "没有任何自动调用方"
assert_not_contains "$REPO/skills/agentspace-doctor/SKILL.zh-CN.md" "收尾协议闸门"

# --- 4) init scripts do not execute doctor ---------------------------------
assert_not_contains "$REPO/skills/agentspace-init/scripts/init-agentspace.sh" '"$TARGET/scripts/doctor.sh"'
assert_not_contains "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" '"$TARGET/scripts/doctor.sh"'

rm -rf "$SB"
echo "PASS t59"
