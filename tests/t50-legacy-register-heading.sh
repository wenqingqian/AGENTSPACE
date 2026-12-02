#!/usr/bin/env bash
# t50: retire-module must work before the schema rename on a workspace whose
# register.md still carries the Chinese heading. This is the documented update
# chain order (v1.7.3 retire-module -> v1.7.4 rename-schema) on a 1.6.1 full
# workspace with a kept module; the row lands in the existing Chinese table and
# a second run is idempotent.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t50)"
WS="$SB/AGENTSPACE"
UPD="$REPO/skills/agentspace-update/scripts/update-assets.sh"

# A kept module: tests.md + a real file under tests/.
mkdir -p "$WS/tests"
printf '#!/usr/bin/env bash\necho test\n' > "$WS/tests/run.sh"
python3 - "$WS/register.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("## Registered modules", "## 已注册模块", 1)
open(p, "w", encoding="utf-8").write(s)
EOF

git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "fixture: legacy registry heading" >/dev/null
git -C "$WS" tag pre-update-v1.8.0

OUT="$(bash "$UPD" "$SB" retire-module tests)"
assert_output_contains "$OUT" "kept tests"
assert_contains "$WS/register.md" "## 已注册模块"
assert_contains "$WS/register.md" "| tests |"
assert_not_contains "$WS/register.md" "## Registered modules"

# Idempotent: the kept module is already registered, nothing is inserted twice.
OUT2="$(bash "$UPD" "$SB" retire-module tests)"
assert_output_contains "$OUT2" "already registered"
COUNT="$(grep -c '^| tests |' "$WS/register.md" || true)"
[ "$COUNT" = "1" ] || fail "expected one tests row, found $COUNT"

echo "PASS t50"
