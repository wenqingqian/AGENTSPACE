#!/usr/bin/env bash
# t59: doctor rules (v1.9.2) — status and mode may run doctor as part of their
# own checks, but the workspace AGENTS.md must not turn it into a fixed
# automatic step, and the doctor skill stays explicit-only. A marker replaces
# doctor.sh so each invocation is visible as a file.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t59)"
WS="$SB/AGENTSPACE"
MARK="$WS/scripts/.doctor-was-run"

cat > "$WS/scripts/doctor.sh" <<'EOF'
#!/usr/bin/env bash
MARK_DIR="$(cd "$(dirname "$0")" && pwd)"
printf 'ran\n' > "$MARK_DIR/.doctor-was-run"
echo "== Done: 0 issues =="
exit 0
EOF

# --- 1) status.sh runs doctor; the overview reflects the result -------------
rm -f "$MARK"
OUT="$(cd "$WS" && bash scripts/status.sh 2>&1)"
[ -f "$MARK" ] || fail "status.sh did not run doctor"
assert_output_contains "$OUT" "doctor 0 issues"

# --- 2) mode.sh --standalone runs doctor -----------------------------------
rm -f "$MARK"
OUT="$(cd "$WS" && bash scripts/mode.sh --standalone 2>&1)"
[ -f "$MARK" ] || fail "mode.sh --standalone did not run doctor"
assert_output_contains "$OUT" "== standalone: doctor check =="

# --- 3) workspace AGENTS.md: no fixed wrap-up doctor step -------------------
for f in "$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md" \
         "$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"; do
  assert_contains "$f" "Doctor is not a fixed step"
  assert_not_contains "$f" "run \`scripts/doctor.sh\` (fix hard errors"
  assert_not_contains "$f" "scripts/doctor.sh\` after every wrap-up"
  wrap_line="$(grep -F '**[MUST] Wrap-up**' "$f" | head -1)"
  assert_output_not_contains "$wrap_line" "doctor.sh"
done

# --- 4) doctor skill: explicit-only skill, script allowed in status/mode ----
assert_contains "$REPO/skills/agentspace-doctor/SKILL.md" "status and mode may run it"
assert_not_contains "$REPO/skills/agentspace-doctor/SKILL.md" "wrap-up gate"
assert_contains "$REPO/skills/agentspace-doctor/SKILL.zh-CN.md" "status 与 mode 可以在各自的检查中调用它"
assert_not_contains "$REPO/skills/agentspace-doctor/SKILL.zh-CN.md" "收尾协议闸门"

# --- 5) init scripts still do not execute doctor ---------------------------
assert_not_contains "$REPO/skills/agentspace-init/scripts/init-agentspace.sh" '"$TARGET/scripts/doctor.sh"'
assert_not_contains "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" '"$TARGET/scripts/doctor.sh"'

rm -rf "$SB"
echo "PASS t59"
