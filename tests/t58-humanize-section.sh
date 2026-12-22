#!/usr/bin/env bash
# t58: Chinese communication rules and module procedures ship as workspace
# rule files under AGENTSPACE/rule/ (generated at init and updated by step 8a),
# registered in workspace AGENTS.md via real relative links; root AGENTS.md
# templates do not carry the Chinese rules section; rules never need hooks.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

FULL="$REPO/skills/agentspace-init/assets/root-AGENTS.md"
LIGHT="$REPO/skills/agentspace-init-light/assets/root-AGENTS.md"
A="$REPO/skills/agentspace-init/assets/agentspace"
EXPECTED_RULES=(plan-packages.md iterations.md modules-and-notes.md discipline.md zh-comm.md)

for f in "$FULL" "$LIGHT"; do
  assert_not_contains "$f" "## 中文场景沟通"
  assert_not_contains "$f" "### 禁词表"
  LAST="$(awk '/^## / { s=$0 } END { print s }' "$f")"
  [ "$LAST" = "## AGENTSPACE" ] || fail "last section of $f is: $LAST"
done

ZH="$A/rule/zh-comm.md"
[ -f "$ZH" ] || fail "missing asset rule/zh-comm.md"
assert_contains "$ZH" "## 中文场景沟通"
assert_contains "$ZH" "### 禁词表"
assert_contains "$ZH" "以下约束只在和用户交流时生效。"
assert_contains "$ZH" "回复先给结论和与用户目标的关系"
assert_contains "$ZH" "写报告时默认用户不了解当前项目"
assert_contains "$ZH" "能说「保存到文件」不说「落盘」"

python3 - "$REPO" "${EXPECTED_RULES[@]}" <<'PYEOF'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
names = sys.argv[2:]
for ag_rel in (
    "skills/agentspace-init/assets/agentspace/AGENTS.md",
    "skills/agentspace-init-light/assets/agentspace/AGENTS.md",
):
    text = (root / ag_rel).read_text()
    for name in names:
        assert f"](rule/{name})" in text, f"{ag_rel} does not link rule/{name}"
        assert (root / "skills/agentspace-init/assets/agentspace/rule" / name).is_file()
for arch_rel in (
    "skills/agentspace-init/assets/agentspace/.agentspace-architecture.json",
    "skills/agentspace-init-light/assets/agentspace/.agentspace-architecture.json",
):
    d = json.loads((root / arch_rel).read_text())
    for name in names:
        meta = d["files"].get(f"rule/{name}")
        assert meta and meta.get("managedBy") == "plugin", f"{arch_rel} missing plugin rule/{name}"
PYEOF

# Full init creates AGENTSPACE/rule/*.md and slim AGENTS.md without hooks or root zh section.
SB="$(build_sandbox t58)"
assert_not_contains "$SB/AGENTS.md" "## 中文场景沟通"
assert_contains "$SB/AGENTS.md" "## AGENTSPACE"
for name in "${EXPECTED_RULES[@]}"; do
  [ -f "$SB/AGENTSPACE/rule/$name" ] || fail "init missing AGENTSPACE/rule/$name"
done
assert_contains "$SB/AGENTSPACE/AGENTS.md" "](rule/zh-comm.md)"
assert_ok bash "$SB/AGENTSPACE/scripts/doctor.sh"
rm -rf "$SB"

# Light init also creates AGENTSPACE/rule/ from full assets and resolves links.
L="$(mktemp -d /tmp/as-test-t58-light-XXXXXX)"
( cd "$L" && bash "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" >/dev/null 2>&1 ) \
  || fail "light init failed"
assert_not_contains "$L/AGENTS.md" "## 中文场景沟通"
for name in "${EXPECTED_RULES[@]}"; do
  [ -f "$L/AGENTSPACE/rule/$name" ] || fail "light init missing AGENTSPACE/rule/$name"
done
assert_ok bash "$L/AGENTSPACE/scripts/doctor.sh"
rm -rf "$L"

echo "PASS t58"
