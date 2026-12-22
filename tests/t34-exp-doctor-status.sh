#!/usr/bin/env bash
# t34: v2 content contract — fixed category directories, no loose root files,
# content_index registration/policy validation, local-only runs, and doctor
# report-only behavior on content faults.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t34)"
WS="$SB/AGENTSPACE"

make_plan_ready "$WS" "content contract plan" dev
PKG="$READY_PLAN_PKG"
for c in config examples research reports runs; do
  [ -d "$PKG/content/$c" ] || fail "standard category missing: $c"
done

commit_ws() { git -C "$WS" -c user.name=test -c user.email=test@test add -A >/dev/null; git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "$1" >/dev/null 2>&1 || true; }
commit_ws "initial content package"
assert_ok bash "$WS/scripts/doctor.sh"

# A loose file at content/ root is forbidden.
printf 'x\n' > "$PKG/content/loose.txt"
commit_ws "loose file fault"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "content/: root entries must be exactly the standard category directories"
rm "$PKG/content/loose.txt"
commit_ws "drop loose file"

# A category file without an index row is reported.
printf 'iters: 1\n' > "$PKG/content/config/run1.yaml"
commit_ws "unregistered config"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "content file is not registered: content/config/run1.yaml"

# Register it with the required tracked policy.
python3 - "$PKG/content_index.md" <<'EOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text().rstrip() + "\n| content/config/run1.yaml | Run configuration | user | agent | tracked | active |\n")
EOF
commit_ws "register config"
assert_ok bash "$WS/scripts/doctor.sh"

# Invalid category and invalid Git policy are both rejected.
mkdir "$PKG/content/custom"
printf 'x\n' > "$PKG/content/custom/file.txt"
commit_ws "custom category fault"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "content/: root entries must be exactly the standard category directories"
rm -f "$PKG/content/custom/file.txt"
rmdir "$PKG/content/custom"
commit_ws "drop custom category"

printf 'run output\n' > "$PKG/content/runs/run.log"
python3 - "$PKG/content_index.md" <<'EOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text().rstrip() + "\n| content/runs/run.log | Raw run | generated | script | tracked | generated |\n")
EOF
commit_ws "runs policy fault"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "Git must be local"
python3 - "$PKG/content_index.md" <<'EOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text().replace("| content/runs/run.log | Raw run | generated | script | tracked | generated |", "| content/runs/run.log | Raw run | generated | script | local | generated |")
p.write_text(s)
EOF
commit_ws "fix runs policy"
assert_ok bash "$WS/scripts/doctor.sh"
if git -C "$WS" ls-files | grep -Fq "content/runs/run.log"; then
  fail "runs/ local artifact was committed"
fi

rm -rf "$SB"
echo "PASS t34"
