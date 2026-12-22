#!/usr/bin/env bash
# t58: Chinese communication rules live in the daily skill's on-demand
# references/zh-comm.md (not in every project's root AGENTS.md); both root
# templates stay compact without the section; SKILL files link all references
# and both init editions produce clean root guides without it.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

FULL="$REPO/skills/agentspace-init/assets/root-AGENTS.md"
LIGHT="$REPO/skills/agentspace-init-light/assets/root-AGENTS.md"
ZH="$REPO/skills/agentspace/references/zh-comm.md"

for f in "$FULL" "$LIGHT"; do
  assert_not_contains "$f" "## 中文场景沟通"
  assert_not_contains "$f" "### 禁词表"
  LAST="$(awk '/^## / { s=$0 } END { print s }' "$f")"
  [ "$LAST" = "## AGENTSPACE" ] || fail "last section of $f is: $LAST"
done

[ -f "$ZH" ] || fail "missing references/zh-comm.md"
assert_contains "$ZH" "## 中文场景沟通"
assert_contains "$ZH" "### 禁词表"
assert_contains "$ZH" "以下约束只在和用户交流时生效。"
assert_contains "$ZH" "回复先给结论和与用户目标的关系"
assert_contains "$ZH" "写报告时默认用户不了解当前项目"
assert_contains "$ZH" "能说「保存到文件」不说「落盘」"

for skill in "$REPO/skills/agentspace/SKILL.md" "$REPO/skills/agentspace/SKILL.zh-CN.md"; do
  for rel in references/plan-packages.md references/iterations.md references/modules-and-notes.md references/zh-comm.md; do
    assert_contains "$skill" "]($rel)"
    [ -f "$REPO/skills/agentspace/$rel" ] || fail "linked reference missing: $rel"
  done
done

WS_ASSET_FULL="$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md"
WS_ASSET_LIGHT="$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"
assert_contains "$WS_ASSET_FULL" "references/zh-comm.md"
assert_contains "$WS_ASSET_LIGHT" "references/zh-comm.md"

# Full init produces a root guide without the section and a slim workspace guide.
SB="$(build_sandbox t58)"
assert_not_contains "$SB/AGENTS.md" "## 中文场景沟通"
assert_not_contains "$SB/AGENTS.md" "### 禁词表"
assert_contains "$SB/AGENTS.md" "## AGENTSPACE"
assert_ok bash "$SB/AGENTSPACE/scripts/doctor.sh"
rm -rf "$SB"

# Light init produces a root guide without the section too.
L="$(mktemp -d /tmp/as-test-t58-light-XXXXXX)"
( cd "$L" && bash "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" >/dev/null 2>&1 ) \
  || fail "light init failed"
assert_not_contains "$L/AGENTS.md" "## 中文场景沟通"
assert_not_contains "$L/AGENTS.md" "### 禁词表"
assert_contains "$L/AGENTS.md" "## AGENTSPACE"
assert_ok bash "$L/AGENTSPACE/scripts/doctor.sh"
rm -rf "$L"

echo "PASS t58"
