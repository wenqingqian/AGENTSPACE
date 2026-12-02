#!/usr/bin/env bash
# t58: v1.9.0 humanize section — both root-AGENTS templates carry the Chinese
# communication section (with the banned-word list) as their last `##` section;
# both init editions install it at the project root; the release budget fits.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

FULL="$REPO/skills/agentspace-init/assets/root-AGENTS.md"
LIGHT="$REPO/skills/agentspace-init-light/assets/root-AGENTS.md"
for f in "$FULL" "$LIGHT"; do
  assert_contains "$f" "## 中文场景沟通"
  assert_contains "$f" "### 禁词表"
  assert_contains "$f" "以下约束只在和用户交流时生效。"
  assert_contains "$f" "回复先给结论和与用户目标的关系"
  assert_contains "$f" "写报告时默认用户不了解当前项目"
  assert_contains "$f" "能说「保存到文件」不说「落盘」"
  LAST="$(awk '/^## / { s=$0 } END { print s }' "$f")"
  [ "$LAST" = "## 中文场景沟通" ] || fail "last section of $f is: $LAST"
done

# Full init installs it at the project root.
SB="$(build_sandbox t58)"
assert_contains "$SB/AGENTS.md" "## 中文场景沟通"
assert_contains "$SB/AGENTS.md" "### 禁词表"
rm -rf "$SB"

# Light init installs it too (run from the project root).
L="$(mktemp -d /tmp/as-test-t58-light-XXXXXX)"
( cd "$L" && bash "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" >/dev/null 2>&1 ) \
  || fail "light init failed"
assert_contains "$L/AGENTS.md" "## 中文场景沟通"
assert_contains "$L/AGENTS.md" "### 禁词表"
rm -rf "$L"

echo "PASS t58"
