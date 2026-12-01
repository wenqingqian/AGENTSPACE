#!/usr/bin/env bash
# t44: sync-agents-md — the deterministic AGENTS.md migration. The plugin-
# managed sections take the canonical asset's text; the mode value, every
# workspace-owned section and every line the workspace added to managed text
# survive; in a user-owned section the plugin's own lines (guidance,
# placeholder) follow the asset and the workspace's lines come through
# unchanged; headings the plugin renamed are
# reported. The migration is idempotent, refuses a missing rollback tag, a
# missing or unrelated baseline and an unclosed code fence, and its output
# passes the verifier's section checks.
#
# The scripts run from a plugin-root stub: the real update scripts and the real
# asset scripts (the library is sourced from there), with a fixture AGENTS.md
# as the canonical asset. The fixture asset is English, the baseline and the
# workspace Chinese, so the heading-rename path is exercised end to end for
# the plugin sections and the user-owned ones alike.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t44)"
WS="$SB/AGENTSPACE"
ASSET="$REPO/skills/agentspace-init/assets/agentspace"
UPD="$REPO/skills/agentspace-update/scripts"
VERSIONS="$REPO/skills/agentspace-update/versions"
TAG="pre-update-v1.7.0"
TMP="$(mktemp -d /tmp/as-test-t44-XXXXXX)" || fail "mktemp"
MARKER_LINE="<!-- workspace additions kept by the update -->"

TARGET="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['version'])" "$ASSET/.agentspace-version.json")"
[ -n "$TARGET" ] || fail "cannot read the workspace version"

gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }
tag_head() { gc tag -f "$TAG" >/dev/null; }

# --- plugin-root stub -------------------------------------------------------
FAKE="$TMP/plugin"
mkdir -p "$FAKE/skills/agentspace-init/assets" \
         "$FAKE/skills/agentspace-update/scripts" \
         "$FAKE/skills/agentspace-update/versions/v$TARGET"
cp -R "$ASSET" "$FAKE/skills/agentspace-init/assets/agentspace"
cp "$UPD"/update-*.sh "$FAKE/skills/agentspace-update/scripts/"
cp "$VERSIONS/v$TARGET/architecture.json" "$FAKE/skills/agentspace-update/versions/v$TARGET/architecture.json"
FAKE_ASSETS="$FAKE/skills/agentspace-init/assets/agentspace"
FAKE_UPD="$FAKE/skills/agentspace-update/scripts"

# --- fixtures: A = canonical asset, B = previous release's asset, W = workspace
cat > "$TMP/A.md" <<'EOF'
# AGENTSPACE Workspace

> Entry file: overview, modules, discipline.

## agentspace mode
hybrid

## Project Overview

<!-- one line: what this project does -->

## Host Repositories

<!-- the host project -->

## Registered Code Repositories

> registry = `.agentspace-repos`

- **Form**: embedded or separate.
- **Audit**: doctor reports.

## Layout

```
AGENTSPACE/
├── AGENTS.md
```

- **Layout**: the tree below is canonical.

## Discipline

- **[MUST] scripts-only**: view files are written by scripts only
- **[MAY] notes**: one note per lesson

## User Rules

> Maintained by the user.

<!-- user rules are appended here -->
EOF
cat > "$TMP/B.md" <<'EOF'
# AGENTSPACE 工作区

> 入口文件: 总览 + 模块 + 纪律。

## agentspace mode
hybrid

## 项目简介

<!-- 一句话: 这个项目做什么 -->

## 根仓库简介

<!-- 宿主项目 -->

## 关键代码仓库

> 登记处 = `.agentspace-repos`

- **形态**: 内嵌或分开。
- **审计**: doctor 报告。

## 结构

```
AGENTSPACE/
├── AGENTS.md
```

- **布局**: 目录结构如下。

## 纪律

- **[MUST] scripts-only**: 视图文件只能由 scripts 改写
- **[MAY] notes**: 一条经验一条笔记

## 用户规则

> 由用户维护。

<!-- 用户规则条目从此处追加 -->
EOF
# W = B with: filled user sections, standalone mode, one reworded plugin line
# in 结构, two added lines and an HTML comment in 纪律, and a custom section.
cat > "$TMP/W.md" <<'EOF'
# AGENTSPACE 工作区

> 入口文件: 总览 + 模块 + 纪律。

## agentspace mode
standalone

## 项目简介

本项目做插件同步的回归验证。

## 根仓库简介

<!-- 宿主项目 -->
宿主是单个仓库, 代码在 src/。

## 关键代码仓库

> 登记处 = `.agentspace-repos`

- **形态**: 内嵌或分开。
- **审计**: doctor 报告。

## 结构

```
AGENTSPACE/
├── AGENTS.md
```

- **布局**: 目录结构如下(工作区改写)。

## 纪律

- **[MUST] scripts-only**: 视图文件只能由 scripts 改写
- **[MAY] notes**: 一条经验一条笔记
- **[MUST] 本地新增**: 每次提交前跑测试
- **[SHOULD] 本地新增**: 提交信息用英文
<!-- 本地补充的纪律 -->

## 插件开发要求

- 插件开发必须先读 DEVELOPMENT.md

## 用户规则

> 由用户维护。

- **[MUST] 本地规则**: 改动前先备份
EOF
printf '# 无关文件\n\n## Alpha\n\nx\n' > "$TMP/unrelated.md"

# --- helpers ----------------------------------------------------------------
cp "$TMP/A.md" "$FAKE_ASSETS/AGENTS.md"
BASELINE="$TMP/B.md"
SYNC_RC=0
SYNC_OUT=""
sync_agents() {  # [extra args]; BASELINE2, when set, adds a second --baseline
  SYNC_RC=0
  if [ -n "${BASELINE2:-}" ]; then
    SYNC_OUT="$(bash "$FAKE_UPD/update-assets.sh" "$SB" sync-agents-md --baseline "$BASELINE" --baseline "$BASELINE2" "$@" 2>&1)" || SYNC_RC=$?
  else
    SYNC_OUT="$(bash "$FAKE_UPD/update-assets.sh" "$SB" sync-agents-md --baseline "$BASELINE" "$@" 2>&1)" || SYNC_RC=$?
  fi
}
install_w() {  # <file> becomes the workspace AGENTS.md, committed and tagged
  cp "$1" "$WS/AGENTS.md"
  commit_all "fixture workspace"
  tag_head
}
section_of() {  # <file> <heading>: the heading through the line before the next "## "
  awk -v h="$2" '$0 == h { on = 1 } on && /^## / && $0 != h { exit } on { print }' "$1"
}
body_after() {  # <file> <heading>: the lines after the heading through the next "## "
  awk -v h="$2" '$0 == h { on = 1; next } on && /^## / { exit } on { print }' "$1"
}
line_of() { { grep -nF -x -- "$2" "$1" || true; } | head -1 | cut -d: -f1; }
drop_tail_blanks() { awk '{ l[NR] = $0 } END { n = NR; while (n > 0 && l[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print l[i] }'; }
drop_edge_blanks() { awk '{ l[NR] = $0 } END { a = 1; b = NR; while (a <= b && l[a] ~ /^[[:space:]]*$/) a++; while (b >= a && l[b] ~ /^[[:space:]]*$/) b--; for (i = a; i <= b; i++) print l[i] }'; }
# the workspace's own lines of a user-owned section: its body minus blank
# lines and the plugin's text for that section (the B fixture's lines)
user_own() {  # <file> <heading>
  body_after "$1" "$2" | tr -d '\r' | grep -vF -x -e '<!-- 一句话: 这个项目做什么 -->' -e '<!-- 宿主项目 -->' \
    -e '> 由用户维护。' -e '<!-- 用户规则条目从此处追加 -->' -e '> Maintained by the user.' \
    -e '<!-- user rules are appended here -->' | drop_edge_blanks
}
before_marker() { awk -v m="$1" '$0 == m { exit } { print }'; }

install_w "$TMP/W.md"

# --- 1. refusals ------------------------------------------------------------
SYNC_RC=0
bash "$FAKE_UPD/update-assets.sh" "$SB" sync-agents-md >/dev/null 2>&1 || SYNC_RC=$?
[ "$SYNC_RC" -eq 3 ] || fail "sync-agents-md without --baseline must be a usage error, got $SYNC_RC"
BASELINE="$TMP/missing-baseline.md"; sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "a missing baseline must be refused"
assert_output_contains "$SYNC_OUT" "baseline not found"
BASELINE="$TMP/unrelated.md"; sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "a baseline that shares no heading must be refused"
assert_output_contains "$SYNC_OUT" "shares no heading"
# a valid first baseline does not launder an unrelated second one: each
# baseline is validated on its own and the offender is named
BASELINE="$TMP/B.md"; BASELINE2="$TMP/unrelated.md"; sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "an unrelated second baseline must be refused"
assert_output_contains "$SYNC_OUT" "shares no heading"
assert_output_contains "$SYNC_OUT" "$TMP/unrelated.md"
cmp -s "$TMP/W.md" "$WS/AGENTS.md" || fail "the refused two-baseline sync changed AGENTS.md"
BASELINE2=""
BASELINE="$TMP/B.md"
cmp -s "$TMP/W.md" "$WS/AGENTS.md" || fail "a refused sync changed AGENTS.md"

gc tag -d "$TAG" >/dev/null
sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "sync-agents-md without a rollback tag at HEAD must be refused"
assert_output_contains "$SYNC_OUT" "no pre-update tag at HEAD"
cmp -s "$TMP/W.md" "$WS/AGENTS.md" || fail "the tagless sync changed AGENTS.md"
tag_head

# --- 2. dry-run: summary only, file untouched --------------------------------
sync_agents --dry-run
[ "$SYNC_RC" -eq 0 ] || fail "sync-agents-md --dry-run failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_sections_replaced: 3"
assert_output_contains "$SYNC_OUT" "agents_md_heading_renamed: ## 项目简介 -> ## Project Overview"
assert_output_contains "$SYNC_OUT" "agents_md_heading_renamed: ## 根仓库简介 -> ## Host Repositories"
assert_output_contains "$SYNC_OUT" "agents_md_heading_renamed: ## 用户规则 -> ## User Rules"
assert_output_contains "$SYNC_OUT" "agents_md_custom_sections: ## 插件开发要求"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
assert_output_contains "$SYNC_OUT" "agents_md_mode: standalone"
assert_output_contains "$SYNC_OUT" "DRY-RUN replaced AGENTS.md"
assert_output_contains "$SYNC_OUT" "DRY-RUN CHANGED AGENTS.md"
if printf '%s\n' "$SYNC_OUT" | grep -q '^CHANGED '; then fail "dry-run printed an unprefixed CHANGED line"; fi
cmp -s "$TMP/W.md" "$WS/AGENTS.md" || fail "sync-agents-md --dry-run changed AGENTS.md"

# --- 3. the migration --------------------------------------------------------
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync-agents-md failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_sections_replaced: 3"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
assert_output_contains "$SYNC_OUT" "agents_md_mode: standalone"
assert_output_contains "$SYNC_OUT" "replaced AGENTS.md"
assert_output_contains "$SYNC_OUT" "CHANGED AGENTS.md"
assert_output_not_contains "$SYNC_OUT" "DRY-RUN"
OUT_FILE="$WS/AGENTS.md"
cp "$OUT_FILE" "$TMP/out1.md"

# section order: A's sections, with the workspace sections W placed between them
EXPECT_ORDER="## agentspace mode
## Project Overview
## Host Repositories
## Registered Code Repositories
## Layout
## Discipline
## 插件开发要求
## User Rules"
[ "$(grep '^## ' "$OUT_FILE")" = "$EXPECT_ORDER" ] || fail "unexpected section order:
$(grep -n '^## ' "$OUT_FILE")"
# a plugin section the release renamed leaves no stub under its old heading
if grep -qE '^## (结构|纪律|关键代码仓库)$' "$OUT_FILE"; then fail "a renamed plugin section kept its old heading"; fi

# managed sections are the asset's text; the workspace's lines follow the marker
for h in "## Registered Code Repositories" "## Layout" "## Discipline"; do
  got="$(section_of "$OUT_FILE" "$h" | before_marker "$MARKER_LINE" | drop_tail_blanks)"
  want="$(section_of "$TMP/A.md" "$h" | drop_tail_blanks)"
  [ "$got" = "$want" ] || fail "managed section is not the asset's text: $h
$got"
done
# the plugin's new line is present
assert_contains "$OUT_FILE" "- **Layout**: the tree below is canonical."

# user-owned sections: the workspace's own lines come through unchanged; the
# plugin's guidance and placeholder inside them follow the asset
for pair in "## 项目简介|## Project Overview" "## 根仓库简介|## Host Repositories" "## 用户规则|## User Rules"; do
  old="${pair%%|*}"; new="${pair##*|}"
  [ "$(user_own "$TMP/W.md" "$old")" = "$(user_own "$OUT_FILE" "$new")" ] \
    || fail "the workspace's own lines of a user-owned section changed: $old -> $new"
done
assert_output_contains "$SYNC_OUT" "agents_md_user_sections_with_content: 3"
ur="$(body_after "$OUT_FILE" "## User Rules")"
assert_output_contains "$ur" "> Maintained by the user."           # the plugin's guidance, in the asset's wording
assert_output_not_contains "$ur" "由用户维护"
assert_output_contains "$ur" "- **[MUST] 本地规则**: 改动前先备份"     # under it, the user's rule
hr="$(body_after "$OUT_FILE" "## Host Repositories")"
assert_output_not_contains "$hr" "<!-- 宿主项目 -->"                # a placeholder does not outlive the content beside it
assert_output_contains "$hr" "宿主是单个仓库, 代码在 src/。"
[ "$(body_after "$OUT_FILE" "## Project Overview" | drop_edge_blanks)" = "本项目做插件同步的回归验证。" ] \
  || fail "Project Overview is not the workspace's line"
[ "$(awk '$0 == "## agentspace mode" { getline; print; exit }' "$OUT_FILE")" = "standalone" ] \
  || fail "the mode value was not kept"

# a plugin section the release renamed carries the workspace's lines along:
# after the asset's text and the marker, in their order, once each
layout_block="$(section_of "$OUT_FILE" "## Layout")"
m="$(printf '%s\n' "$layout_block" | line_of - "$MARKER_LINE")"
a_asset="$(printf '%s\n' "$layout_block" | line_of - '- **Layout**: the tree below is canonical.')"
a1="$(printf '%s\n' "$layout_block" | line_of - '- **布局**: 目录结构如下(工作区改写)。')"
[ -n "$a_asset" ] && [ -n "$m" ] && [ -n "$a1" ] || fail "the 结构 addition did not land in Layout:
$layout_block"
[ "$a_asset" -lt "$m" ] && [ "$m" -lt "$a1" ] || fail "the Layout addition is not after the marker:
$layout_block"
disc_block="$(section_of "$OUT_FILE" "## Discipline")"
assert_output_not_contains "$disc_block" "视图文件只能由 scripts 改写"
m="$(printf '%s\n' "$disc_block" | line_of - "$MARKER_LINE")"
a1="$(printf '%s\n' "$disc_block" | line_of - '- **[MUST] 本地新增**: 每次提交前跑测试')"
a2="$(printf '%s\n' "$disc_block" | line_of - '- **[SHOULD] 本地新增**: 提交信息用英文')"
a3="$(printf '%s\n' "$disc_block" | line_of - '<!-- 本地补充的纪律 -->')"
[ -n "$m" ] && [ -n "$a1" ] && [ -n "$a2" ] && [ -n "$a3" ] || fail "added lines missing from the Discipline block:
$disc_block"
[ "$m" -lt "$a1" ] && [ "$a1" -lt "$a2" ] && [ "$a2" -lt "$a3" ] || fail "added lines are not in order after the marker:
$disc_block"
[ "$(grep -cF -- "$MARKER_LINE" "$OUT_FILE" || true)" = "2" ] || fail "expected exactly one marker block in Layout and in Discipline"

# the custom section is verbatim and directly after the section that preceded it
[ "$(section_of "$TMP/W.md" "## 插件开发要求")" = "$(section_of "$OUT_FILE" "## 插件开发要求")" ] \
  || fail "the custom section was not kept verbatim"
n_cust="$(line_of "$OUT_FILE" "## 插件开发要求")"
[ "$(sed -n "$((n_cust - 1))p" "$OUT_FILE")" = "" ] || fail "no blank line before the custom section"
[ "$(sed -n "$((n_cust - 2))p" "$OUT_FILE")" = "<!-- 本地补充的纪律 -->" ] \
  || fail "the custom section does not follow the section that preceded it"

# exactly one trailing newline
[ "$(tail -c 1 "$OUT_FILE" | od -An -tx1 | tr -d ' ')" = "0a" ] || fail "output does not end with a newline"
if [ "$(tail -c 2 "$OUT_FILE" | od -An -tx1 | tr -d ' ')" = "0a0a" ]; then fail "output ends with a blank line"; fi

# --- 4. idempotent: a second run on its own output changes nothing -----------
sync_agents --dry-run
assert_output_contains "$SYNC_OUT" "agents_md_sections_replaced: 0"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
assert_output_contains "$SYNC_OUT" "same AGENTS.md"
assert_output_not_contains "$SYNC_OUT" "CHANGED"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "the second sync failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "same AGENTS.md"
assert_output_not_contains "$SYNC_OUT" "CHANGED"
cmp -s "$TMP/out1.md" "$OUT_FILE" || fail "sync-agents-md is not idempotent"

# --- 4b. a W whose final section is custom syncs cleanly ---------------------
# The duplicate-user-heading scan walks every section: when the LAST section
# is not user-owned, its per-iteration result must not fail the pipeline.
{ cat "$TMP/W.md"; printf '\n## 尾部自定义\n\n- 自定义尾部内容\n'; } > "$TMP/W-last.md"
install_w "$TMP/W-last.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "a W ending on a custom section must sync: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_custom_sections: ## 尾部自定义"
[ "$(section_of "$OUT_FILE" "## 尾部自定义")" = "$(section_of "$TMP/W-last.md" "## 尾部自定义")" ] \
  || fail "the trailing custom section was not kept verbatim"

# --- 5. light -> full: an edition block the asset lacks disappears ----------
awk '{ print } /^standalone$/ && !done { print ""; print "## agentspace edition"; print "light"; done = 1 }' \
  "$TMP/W.md" > "$TMP/W-edition.md"
grep -q '^## agentspace edition$' "$TMP/W-edition.md" || fail "fixture broken: no edition block"
install_w "$TMP/W-edition.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync with an edition block failed: $SYNC_OUT"
assert_not_contains "$OUT_FILE" "agentspace edition"
cmp -s "$TMP/out1.md" "$OUT_FILE" || fail "an edition block changed the migration result"

# --- 6. a line the workspace added to the preamble survives ------------------
awk '{ print } /^> 入口文件/ && !done { print "> 本地补充的入口说明"; done = 1 }' "$TMP/W.md" > "$TMP/W-preamble.md"
install_w "$TMP/W-preamble.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync with a preamble addition failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 5"
n_marker="$(line_of "$OUT_FILE" "$MARKER_LINE")"
n_added="$(line_of "$OUT_FILE" "> 本地补充的入口说明")"
n_mode="$(line_of "$OUT_FILE" "## agentspace mode")"
[ -n "$n_marker" ] && [ -n "$n_added" ] && [ "$n_marker" -lt "$n_added" ] && [ "$n_added" -lt "$n_mode" ] \
  || fail "the preamble addition is not kept before the first section:
$(head -9 "$OUT_FILE")"
cp "$OUT_FILE" "$TMP/out-preamble.md"
sync_agents
assert_output_contains "$SYNC_OUT" "same AGENTS.md"
cmp -s "$TMP/out-preamble.md" "$OUT_FILE" || fail "the preamble case is not idempotent"

# --- 7. an unclosed code fence hides section boundaries: refused -------------
{ cat "$TMP/W.md"; printf '```\n'; } > "$TMP/W-fence.md"
install_w "$TMP/W-fence.md"
sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "an unclosed code fence must be refused"
assert_output_contains "$SYNC_OUT" "unclosed"
cmp -s "$TMP/W-fence.md" "$OUT_FILE" || fail "the refused sync changed AGENTS.md"

# --- 7b. a user-owned heading present twice: refused (the first section would
#          silently hide the second) ------------------------------------------
{ cat "$TMP/W.md"; printf '\n## 用户规则\n\n- [MUST] 重复的一节\n'; } > "$TMP/W-dup.md"
install_w "$TMP/W-dup.md"
sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "a duplicated user-owned heading must be refused"
assert_output_contains "$SYNC_OUT" "more than once"
assert_output_contains "$SYNC_OUT" "## User Rules"
cmp -s "$TMP/W-dup.md" "$OUT_FILE" || fail "the refused sync changed AGENTS.md"

# --- 7c. ~~~ fences: a "## " line inside stays content -----------------------
python3 - "$TMP/W.md" "$TMP/W-tilde.md" <<'EOF'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old = "## 插件开发要求\n\n- 插件开发必须先读 DEVELOPMENT.md\n"
new = "## 插件开发要求\n\n~~~\n## 不是标题\n- 围栏里的行原样保留\n~~~\n"
assert old in s, "fixture anchor missing"
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, new, 1))
EOF
install_w "$TMP/W-tilde.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync with a ~~~ fence failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_custom_sections: ## 插件开发要求"
assert_output_not_contains "$SYNC_OUT" "agents_md_custom_sections: ## 不是标题"
[ "$(section_of "$OUT_FILE" "## 插件开发要求")" = "$(section_of "$TMP/W-tilde.md" "## 插件开发要求")" ] \
  || fail "the ~~~ fenced content did not survive inside its section"
sync_agents
assert_output_contains "$SYNC_OUT" "same AGENTS.md"

# an unclosed ~~~ fence is refused like an unclosed ``` fence
{ cat "$TMP/W.md"; printf '~~~\n'; } > "$TMP/W-tilde-open.md"
install_w "$TMP/W-tilde-open.md"
sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "an unclosed ~~~ fence must be refused"
assert_output_contains "$SYNC_OUT" "unclosed"

# --- 7c2. a user-owned section the workspace stripped of the plugin's guidance:
#           the guidance comes back in the asset's wording, the rule stays ----
python3 - "$TMP/W.md" "$TMP/W-bare.md" <<'EOF'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old = "## 用户规则\n\n> 由用户维护。\n\n- **[MUST] 本地规则**: 改动前先备份\n"
assert s.count(old) == 1, "fixture anchor missing"
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, "## 用户规则\n\n- **[MUST] 本地规则**: 改动前先备份\n"))
EOF
install_w "$TMP/W-bare.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync of a section without the plugin guidance failed: $SYNC_OUT"
[ "$(body_after "$OUT_FILE" "## User Rules" | tr -d '\r')" = "$(body_after "$TMP/out1.md" "## User Rules")" ] \
  || fail "a user-owned section must end up the same whether or not the guidance was still there"

# --- 7d. a UTF-8 BOM on the first line is not a phantom addition -------------
{ printf '\xef\xbb\xbf'; cat "$TMP/W.md"; } > "$TMP/W-bom.md"
install_w "$TMP/W-bom.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync of a BOM'd workspace failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
[ "$(head -c 3 "$OUT_FILE" | od -An -tx1 | tr -d ' ')" != "efbbbf" ] || fail "the BOM was re-emitted"
[ "$(sed -n '1p' "$OUT_FILE")" = "# AGENTSPACE Workspace" ] || fail "the first line is not the asset title"
sync_agents
assert_output_contains "$SYNC_OUT" "same AGENTS.md"

# --- 7e. a CRLF workspace file: managed text compares without \r -------------
python3 - "$TMP/W.md" "$TMP/W-crlf.md" <<'EOF'
import sys
data = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(data.replace(b"\n", b"\r\n"))
EOF
install_w "$TMP/W-crlf.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync of a CRLF workspace failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
# one marker block per section that holds additions (Layout and Discipline) —
# the CR lines must not multiply markers or re-emit the managed text
[ "$(grep -cF -- "$MARKER_LINE" "$OUT_FILE" || true)" = "2" ] || fail "one marker block per section with additions expected"
if body_after "$OUT_FILE" "## Discipline" | grep -q $'\r'; then fail "CR found in a managed section"; fi
# the user-owned body survives byte-identically: same content as the LF twin
# (body_after cannot match a CRLF heading, hence the twin) AND the CRs intact
python3 - "$TMP/W-crlf.md" "$TMP/W-lf.md" <<'EOF'
import sys
open(sys.argv[2], "wb").write(open(sys.argv[1], "rb").read().replace(b"\r\n", b"\n"))
EOF
[ "$(user_own "$OUT_FILE" "## User Rules")" = "$(user_own "$TMP/W-lf.md" "## 用户规则")" ] \
  || fail "the CRLF user-owned body changed content"
[ "$(body_after "$OUT_FILE" "## User Rules" | grep -c $'\r' || true)" -ge 1 ] \
  || fail "the user's own line lost its CRLF ending"
sync_agents
assert_output_contains "$SYNC_OUT" "same AGENTS.md"

# --- 7f. a user fenced block travels whole; the baseline's own fences stay ---
# The baseline ships bare ``` delimiters of its own (its 结构 tree), so a user
# block that opens with a bare ``` loses fence lines to the known set unless a
# fenced block is kept — or dropped — as one piece.
python3 - "$TMP/B.md" "$TMP/W-fence.md" <<'EOF'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old = "## 纪律\n\n- **[MUST] scripts-only**: 视图文件只能由 scripts 改写\n- **[MAY] notes**: 一条经验一条笔记\n"
new = old + "```bash\necho 用户添加的 bash 块\n```\n\n```\nbare 块第一行\nbare 块第二行\n```\n"
assert s.count(old) == 1, "fixture anchor missing"
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, new, 1))
EOF
install_w "$TMP/W-fence.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync of a workspace with user fenced blocks failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 7"
# every line of both blocks comes through, in order, inside the additions region
python3 - "$OUT_FILE" <<'EOF' || fail "the user fenced blocks did not come through whole"
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
i = lines.index("## Discipline")
j = i + 1
while j < len(lines) and not lines[j].startswith("## "):
    j += 1
disc = lines[i:j]
def find_block(seq, sub):
    for k in range(len(seq) - len(sub) + 1):
        if seq[k:k + len(sub)] == sub:
            return k
    return -1
bash_block = ["```bash", "echo 用户添加的 bash 块", "```"]
bare_block = ["```", "bare 块第一行", "bare 块第二行", "```"]
kb = find_block(disc, bash_block)
kn = find_block(disc, bare_block)
assert kb >= 0, "the ```bash block lost a fence line:\n" + "\n".join(disc)
assert kn >= 0, "the bare block lost a fence line:\n" + "\n".join(disc)
m = disc.index("<!-- workspace additions kept by the update -->")
assert kb > m and kn > m, "a fenced block landed outside the additions region"
EOF
nfence="$(grep -c '^[[:space:]]*```' "$OUT_FILE" || true)"
[ "$(( ${nfence:-0} % 2 ))" -eq 0 ] || fail "the output carries an unclosed fence ($nfence delimiters)"
# no regression: the baseline's own fenced structure never joins the additions
for h in "## Layout" "## Discipline"; do
  got="$(section_of "$OUT_FILE" "$h" | before_marker "$MARKER_LINE" | drop_tail_blanks)"
  want="$(section_of "$TMP/A.md" "$h" | drop_tail_blanks)"
  [ "$got" = "$want" ] || fail "the baseline's own fenced text leaked into the managed section: $h
$got"
done
cp "$OUT_FILE" "$TMP/out-fence.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "the second sync failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 7"
assert_output_contains "$SYNC_OUT" "same AGENTS.md"
cmp -s "$TMP/out-fence.md" "$OUT_FILE" || fail "the fenced-block case is not idempotent"

# --- 8. the verifier accepts the migrated file's sections --------------------
install_w "$TMP/W.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync failed before verification: $SYNC_OUT"
cp "$OUT_FILE" "$TMP/out-w.md"
# the baselines travel with the verification (6.7 of the update skill): only
# they let the verifier tell the plugin's renewed guidance from a user edit
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify of the migrated file failed: $VER"
assert_output_contains "$VER" "agents_md_user_sections: match"
assert_output_contains "$VER" "agents_md_sections_preserved: 1"
assert_output_contains "$VER" "agents_md_heading_renamed: ## 项目简介 -> ## Project Overview"
assert_output_contains "$VER" "agents_md_heading_renamed: ## 根仓库简介 -> ## Host Repositories"
assert_output_contains "$VER" "agents_md_heading_renamed: ## 用户规则 -> ## User Rules"
assert_output_not_contains "$VER" "user-owned AGENTS.md section"
assert_output_not_contains "$VER" "agents_md_new_section: "
# without the baseline the same file is a changed user section: the verifier
# cannot know the old guidance was the plugin's, so it refuses to vouch for it
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify without the baseline must not vouch for renewed guidance: $VER"
assert_output_contains "$VER" "agents_md_user_sections: differ"

# ... and a user line lost or edited inside a user-owned section
python3 - "$OUT_FILE" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s.replace("- **[MUST] 本地规则**: 改动前先备份", "- **[MUST] 本地规则**: 改动前不必备份", 1))
EOF
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL on a user line edited inside a user-owned section: $VER"
assert_output_contains "$VER" "user-owned AGENTS.md section changed: ## User Rules"
gc checkout "$TAG" -- AGENTS.md 2>/dev/null || true
cp "$TMP/out-w.md" "$OUT_FILE"

# ... and still catches a custom section altered after the migration
python3 - "$OUT_FILE" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s.replace("- 插件开发必须先读 DEVELOPMENT.md", "- 改动后的自定义要求", 1))
EOF
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL on a custom section altered after the migration: $VER"
assert_output_contains "$VER" "user-owned AGENTS.md section changed: ## 插件开发要求"

# --- 8b. a plugin section the release removed, under its other spelling -------
# The tag's architecture snapshot names the section by its English heading,
# the workspace file by the Chinese one. The sync reduces it to its heading
# and the workspace's lines; the verifier must still recognise it as
# plugin-managed before the update, not hold its body as workspace content.
awk '$0 == "## Layout" { skip = 1 } skip && /^## / && $0 != "## Layout" { skip = 0 } !skip { print }' \
  "$TMP/A.md" > "$FAKE_ASSETS/AGENTS.md"
# HEAD still holds W.md and the tag still points at it: restore the file only
cp "$TMP/W.md" "$WS/AGENTS.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync against an asset without Layout failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_custom_sections: ## 结构"
[ "$(section_of "$OUT_FILE" "## 结构" | drop_tail_blanks)" = "## 结构

$MARKER_LINE
- **布局**: 目录结构如下(工作区改写)。" ] || fail "the removed section is not its heading plus the workspace's lines:
$(section_of "$OUT_FILE" "## 结构")"
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS on a plugin section the release removed: $VER"
assert_output_contains "$VER" "agents_md_sections_preserved: 1"
assert_output_not_contains "$VER" "user-owned AGENTS.md section"
cp "$TMP/A.md" "$FAKE_ASSETS/AGENTS.md"

# --- 9. --synced: a skipped sync is caught; the option is repeatable ---------
BASELINE="$TMP/B.md"
cp "$TMP/B.md" "$WS/AGENTS.md"
commit_all "workspace still at the baseline text (sync never ran)"
tag_head
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must catch a skipped sync: $VER"
assert_output_contains "$VER" "sync skipped or incomplete"
# the surviving lines are named — the preamble's and those of the managed
# sections, which the heading alias table recognises under their old spelling
assert_output_contains "$VER" "(sync skipped or incomplete): > 入口文件: 总览 + 模块 + 纪律。"
assert_output_contains "$VER" "(sync skipped or incomplete): - **[MUST] scripts-only**: 视图文件只能由 scripts 改写"
assert_output_contains "$VER" "(sync skipped or incomplete): - **形态**: 内嵌或分开。"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "sync failed: $SYNC_OUT"
# a pristine workspace (nothing of its own anywhere) converges to the asset
cmp -s "$TMP/A.md" "$OUT_FILE" || fail "a pristine workspace did not converge to the asset:
$(diff "$TMP/A.md" "$OUT_FILE" | head -12)"
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS after the sync ran: $VER"
assert_output_contains "$VER" "sync_dropped_refs: 0"
# without --synced the verifier runs no sync check and does not recognise the
# plugin's renewed guidance: a synced file reads as changed user sections
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify without --synced must not vouch for a synced file: $VER"
assert_output_contains "$VER" "sync_dropped_refs: 0"
assert_output_contains "$VER" "agents_md_user_sections: differ"
# two baselines on one invocation are accepted
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" --synced "$TMP/A.md" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "two baselines must be accepted on one invocation: $VER"
# a missing second baseline file is a failure
VER_RC=0
VER="$(bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced "$BASELINE" --synced "$TMP/missing-baseline.md" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "a missing baseline file must fail: $VER"
assert_output_contains "$VER" "sync baseline not found"
# --synced without a value is a usage error
VER_RC=0
bash "$FAKE_UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --synced >/dev/null 2>&1 || VER_RC=$?
[ "$VER_RC" -eq 3 ] || fail "--synced without a value must be a usage error, got $VER_RC"

# --- 10. several baselines on one line: one per workspace edition -------------
# A light workspace holds lines the light asset shipped and the full one never
# did. Known from the full baseline alone they read as workspace additions and
# survive the sync; named together the baselines cover either edition, so one
# changelog line serves every workspace.
awk '{ print } /^- \*\*\[MAY\] notes\*\*: 一条经验一条笔记$/ { print "- **[SHOULD] 轻量专属**: 仅轻量资产带有的插件文本" }' \
  "$TMP/B.md" > "$TMP/BL.md"
grep -q '轻量专属' "$TMP/BL.md" || fail "fixture broken: BL has no light-only line"
python3 - "$TMP/W.md" "$TMP/W-light.md" <<'EOF'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
ed = "standalone\n\n## agentspace edition\nlight\n"
line = "- **[SHOULD] 轻量专属**: 仅轻量资产带有的插件文本\n"
assert "standalone\n" in s and "- **[MAY] notes**: 一条经验一条笔记\n" in s, "fixture anchors missing"
s = s.replace("standalone\n", ed, 1)
s = s.replace("- **[MAY] notes**: 一条经验一条笔记\n", "- **[MAY] notes**: 一条经验一条笔记\n" + line, 1)
open(sys.argv[2], "w", encoding="utf-8").write(s)
EOF
BASELINE2=""
install_w "$TMP/W-light.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "single-baseline sync of a light-shaped workspace failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 5"
assert_contains "$OUT_FILE" "轻量专属"

BASELINE2="$TMP/BL.md"
# HEAD and the tag already hold W-light.md; the sync above was never committed
cp "$TMP/W-light.md" "$WS/AGENTS.md"
sync_agents
[ "$SYNC_RC" -eq 0 ] || fail "two-baseline sync failed: $SYNC_OUT"
assert_output_contains "$SYNC_OUT" "agents_md_additions_kept: 4"
assert_not_contains "$OUT_FILE" "轻量专属"
assert_not_contains "$OUT_FILE" "agentspace edition"
cmp -s "$TMP/out1.md" "$OUT_FILE" || fail "the two-baseline sync is not the full workspace's result"
sync_agents
assert_output_contains "$SYNC_OUT" "same AGENTS.md"
# a missing baseline among several is refused before anything is written
# (HEAD still holds W-light.md and the tag still points at it)
cp "$TMP/W-light.md" "$WS/AGENTS.md"
BASELINE2="$TMP/missing-baseline.md"
sync_agents
[ "$SYNC_RC" -eq 1 ] || fail "a missing second baseline must be refused"
assert_output_contains "$SYNC_OUT" "baseline not found"
cmp -s "$TMP/W-light.md" "$OUT_FILE" || fail "the refused two-baseline sync changed AGENTS.md"
# --baseline without a value is a usage error
SYNC_RC=0
bash "$FAKE_UPD/update-assets.sh" "$SB" sync-agents-md --baseline "$TMP/B.md" --baseline >/dev/null 2>&1 || SYNC_RC=$?
[ "$SYNC_RC" -eq 3 ] || fail "--baseline without a value must be a usage error, got $SYNC_RC"

# --- 11. ul_agents_own_lines: a scratch mktemp failure is a hard failure -----
# A swallowed failure would read as "the user wrote nothing here" and drop the
# section's real lines. Both calls run in a subshell so the die path cannot
# kill the test.
OWN_RC=0
OWN_ERR="$(UL_PROJECT_ROOT="$SB" bash -c '
  . "$1/update-lib.sh"
  ul_agents_own_lines "$2" "## User Rules" /nonexistent-as-scratch "$3" "$4"
' _ "$FAKE_UPD" "$TMP/W.md" "$FAKE_ASSETS/AGENTS.md" "$TMP/B.md" 2>&1)" || OWN_RC=$?
[ "$OWN_RC" -ne 0 ] || fail "a scratch mktemp failure must fail ul_agents_own_lines"
assert_output_contains "$OWN_ERR" "ul_agents_own_lines"
OWN_OUT="$(UL_PROJECT_ROOT="$SB" bash -c '
  . "$1/update-lib.sh"
  ul_agents_own_lines "$2" "## User Rules" "$5" "$3" "$4"
' _ "$FAKE_UPD" "$TMP/W.md" "$FAKE_ASSETS/AGENTS.md" "$TMP/B.md" "$TMP")"
[ "$(printf '%s\n' "$OWN_OUT" | drop_edge_blanks)" = "- **[MUST] 本地规则**: 改动前先备份" ] \
  || fail "with a real scratch directory ul_agents_own_lines returned: $OWN_OUT"

rm -rf "$SB" "$TMP"
echo "PASS t44"
