#!/usr/bin/env bash
# t41: agentspace-parallel deprecation contract — the skill is kept but no
# longer the default route: the bilingual descriptions are one-line deprecated
# markers (v1.8.2 description diet, no generic triggers), the body opens with
# the two-case gate before §0 and §2 starts with it, the asset AGENTS.md
# convention line makes native worktrees the default (light asset
# byte-identical), templates and the daily skill stop pointing at it, and the
# machinery still runs end to end.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

EN="$REPO/skills/agentspace-parallel/SKILL.md"
ZH="$REPO/skills/agentspace-parallel/SKILL.zh-CN.md"
FULL="$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md"
LIGHT="$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md"
CL="$REPO/skills/agentspace-update/versions/v1.7.0/CHANGELOG.md"
CL_V100="$REPO/skills/agentspace-update/versions/v1.0.0/CHANGELOG.md"
TMP="$(mktemp -d /tmp/as-test-t41-XXXXXX)" || fail "mktemp"

# --- A. skill texts: one-line active (explicit-only) deprecated description
en_line="$(grep -m1 '^description:' "$EN")" || fail "SKILL.md description line missing"
zh_line="$(grep -m1 '^description:' "$ZH")" || fail "SKILL.zh-CN.md description line missing"
en_desc="${en_line#description: }"; en_desc="${en_desc#\"}"; en_desc="${en_desc%\"}"
zh_desc="${zh_line#description: }"; zh_desc="${zh_desc#\"}"; zh_desc="${zh_desc%\"}"
case "$en_desc" in
  "Explicit-only:"*) ;;
  *) fail "EN description must be an active Explicit-only routing label" ;;
esac
case "$zh_desc" in
  "仅显式:"*) ;;
  *) fail "ZH description must be an active 仅显式 routing label" ;;
esac
# v1.8.2 taxonomy budget: active routing labels are <= 256; detail stays in the body.
desc_len() { python3 -X utf8 -c 'import sys; print(len(sys.argv[1]))' "$1"; }
en_len="$(desc_len "$en_desc")"
zh_len="$(desc_len "$zh_desc")"
[ "$en_len" -le 256 ] || fail "EN description $en_len chars over the 256 budget"
[ "$zh_len" -le 256 ] || fail "ZH description $zh_len chars over the 256 budget"
assert_output_contains "$en_desc" "deprecated"
assert_output_contains "$en_desc" "forbidden to use"
assert_output_contains "$zh_desc" "已弃用"
assert_output_contains "$zh_desc" "绝对禁止使用"
# The minimal label must NOT carry the old routing detail: no native-worktree
# default, no fix-only scope, no skill name trigger. Those live in the body.
assert_output_not_contains "$en_desc" "native worktrees are the default"
assert_output_not_contains "$en_desc" "fix-only"
assert_output_not_contains "$zh_desc" "宿主原生 worktree"
assert_output_not_contains "$zh_desc" "只修缺陷"
# generic trigger phrases must be gone from the DESCRIPTION lines only — the EN
# body quotes "work on two plans at once" as a negative example
assert_output_not_contains "$en_desc" "work on two plans at once"
assert_output_not_contains "$zh_desc" "同时做第二个 plan"
# the detailed deprecation contract stays in the body, not the description
assert_contains "$EN" "that is the default for running parallel plans"
assert_contains "$ZH" "跑并行 plan 的默认方式"

# --- A. body: the gate section precedes §0 and §2 opens with it -------------
assert_contains "$EN" "## Deprecation gate (read this first)"
assert_contains "$EN" "propose it once with the reason and wait for the user's confirmation"
assert_contains "$EN" "fix-only (no new features)"
assert_contains "$ZH" "## 弃用闸门(先读这里)"
assert_contains "$ZH" "附理由提议一次并等待用户确认"
assert_contains "$ZH" "只修缺陷、不加新功能"
gate_en="$(grep -nF -- "## Deprecation gate (read this first)" "$EN" | head -1 | cut -d: -f1 || true)"
iron_en="$(grep -nF -- "## 0. Iron rules" "$EN" | head -1 | cut -d: -f1 || true)"
gate_zh="$(grep -nF -- "## 弃用闸门(先读这里)" "$ZH" | head -1 | cut -d: -f1 || true)"
iron_zh="$(grep -nF -- "## 0. 铁律" "$ZH" | head -1 | cut -d: -f1 || true)"
[ -n "$gate_en" ] && [ -n "$iron_en" ] || fail "EN gate/iron-rules heading missing"
[ -n "$gate_zh" ] && [ -n "$iron_zh" ] || fail "ZH gate/iron-rules heading missing"
[ "$gate_en" -lt "$iron_en" ] || fail "EN gate heading (line $gate_en) must precede the iron rules (line $iron_en)"
[ "$gate_zh" -lt "$iron_zh" ] || fail "ZH gate heading (line $gate_zh) must precede the iron rules (line $iron_zh)"
first_after_heading() {  # <file> <exact heading line> -> first non-blank line after it
  awk -v h="$2" '$0 == h { f = 1; next } f && $0 !~ /^[[:space:]]*$/ { print; exit }' "$1"
}
sec2_en="$(first_after_heading "$EN" "## 2. Applicability check (before touching any command)")"
sec2_zh="$(first_after_heading "$ZH" "## 2. 适用性检查(动命令之前)")"
case "$sec2_en" in
  "- **Deprecation gate**:"*) ;;
  *) fail "EN §2 first bullet must be the deprecation gate; got: $sec2_en" ;;
esac
case "$sec2_zh" in
  "- **弃用闸门**:"*) ;;
  *) fail "ZH §2 first bullet must be the deprecation gate; got: $sec2_zh" ;;
esac
# heading-level parity, same method as verify-release [8] (fenced blocks stripped)
awk '/^```/{f=!f} !f' "$EN" | grep -o '^#\+' > "$TMP/en.headings"
awk '/^```/{f=!f} !f' "$ZH" | grep -o '^#\+' > "$TMP/zh.headings"
if ! diff -q "$TMP/en.headings" "$TMP/zh.headings" >/dev/null; then
  diff "$TMP/en.headings" "$TMP/zh.headings" | head -10
  fail "heading-level parity mismatch (EN vs zh-CN)"
fi
# kept-not-gutted: the surviving mechanism sections are still in the body
assert_contains "$EN" "## 8. Merge-back: CAS squash (the only legal sequence)"
assert_contains "$EN" "parallel-workspace.sh --worktree"
assert_contains "$ZH" "## 8. merge 回主线: CAS squash(唯一合法序列)"

# --- B. asset AGENTS.md: one convention line, new default + exceptions ------
# (English since v1.7.2; the Chinese wording it migrated from is pinned in G)
CONV_PREFIX='- **[MUST] Parallel work**'
conv_count_full="$(grep -cF -- "$CONV_PREFIX" "$FULL" || true)"
conv_count_light="$(grep -cF -- "$CONV_PREFIX" "$LIGHT" || true)"
[ "$conv_count_full" -eq 1 ] || fail "full asset: expected exactly one Parallel work line, got $conv_count_full"
[ "$conv_count_light" -eq 1 ] || fail "light asset: expected exactly one Parallel work line, got $conv_count_light"
CONV="$(grep -m 1 -F -- "$CONV_PREFIX" "$FULL" || true)"
CONV_LIGHT="$(grep -m 1 -F -- "$CONV_PREFIX" "$LIGHT" || true)"
[ -n "$CONV" ] || fail "full asset convention line unreadable"
assert_output_contains "$CONV" "parallel plans default to the host agent's native worktree feature"
assert_output_contains "$CONV" "deprecated — kept, fix-only"
assert_output_contains "$CONV" "only on the user's explicit request"
assert_output_contains "$CONV" "native worktrees are unsuitable and the agent proposes it once with a reason and the user confirms"
# the convention's sub-rules travel with it
assert_contains "$FULL" "call the ledger scripts and the commit gate through the project root that holds it"
assert_contains "$FULL" "Merge back as exactly one squash commit per repo per plan"
assert_contains "$FULL" ".locks/ledger/"
assert_contains "$LIGHT" "Merge back as exactly one squash commit per repo per plan"
[ "$CONV" = "$CONV_LIGHT" ] || fail "full and light asset convention lines are not byte-identical"
# the convention's sub-rules travel with it (the deprecated skill is never the default route)
assert_not_contains "$FULL" "多 plan 并行开发走 agentspace-parallel skill"
assert_not_contains "$LIGHT" "多 plan 并行开发走 agentspace-parallel skill"

# --- C. templates: neutral comments, no skill pointer -----------------------
assert_not_contains "$ASSETS/templates/plan.md" "agentspace-parallel"
assert_not_contains "$ASSETS/templates/iteration-readme.md" "agentspace-parallel"
assert_contains "$ASSETS/templates/plan.md" "use it to decide whether this change surface intersects another in-progress plan"
assert_contains "$ASSETS/templates/iteration-readme.md" "<repo> <worktree branch>:<base-sha>"

# --- D. the default daily skill does not route to the deprecated one --------
assert_not_contains "$REPO/skills/agentspace/SKILL.md" "agentspace-parallel"
assert_not_contains "$REPO/skills/agentspace/SKILL.zh-CN.md" "agentspace-parallel"

# --- E. machinery kept and still functional ---------------------------------
[ -f "$ASSETS/scripts/parallel-workspace.sh" ] || fail "assets parallel-workspace.sh removed (kept-not-gutted violated)"
assert_contains "$ASSETS/.gitignore" ".agentspace-parallel-workspace.txt"
assert_contains "$REPO/skills/agentspace-update/versions/v1.7.0/architecture.json" '"scripts/parallel-workspace.sh"'

SB="$(build_sandbox t41)"
WS="$SB/AGENTSPACE"
PWS="$WS/scripts/parallel-workspace.sh"
DATA="$WS/.agentspace-parallel-workspace.txt"
OUT="$(bash "$PWS" --init 1 "deprecated lane" "kept-alive")"
assert_output_contains "$OUT" "registered: PLAN|0001|doing|deprecated lane|kept-alive"
[ -f "$DATA" ] || fail "collaboration table missing after --init"
OUT="$(bash "$PWS" --show)"
assert_output_contains "$OUT" "PLAN|0001|doing|deprecated lane|"
OUT="$(bash "$PWS" --remove 1)"
assert_output_contains "$OUT" "removed: plan 0001"
# the deployed workspace carries the rewritten convention line, not the old route
assert_contains "$WS/AGENTS.md" "default to the host agent's native worktree feature"
assert_not_contains "$WS/AGENTS.md" "多 plan 并行开发走 agentspace-parallel skill"

# --- F. README bilingual sync -----------------------------------------------
assert_contains "$REPO/README.md" '`agentspace-parallel`** — **deprecated (v1.7.0)**'
assert_contains "$REPO/README.md" "- **v1.7.0**"
assert_contains "$REPO/README.zh-CN.md" '`agentspace-parallel`** — **已弃用(v1.7.0)**'
assert_contains "$REPO/README.zh-CN.md" "- **v1.7.0**"

# --- G. changelog <-> archived asset <-> v1.0.0 history integrity ------------
# The v1.7.0 changelog's fenced replacement was the asset line of the Chinese
# era verbatim: it must still equal the line archived with v1.7.1 (the last
# release before the English rewrite carried it over through the sync), and
# its old-line anchor must be a prefix of the line the v1.0.0 archive quotes.
python3 - "$CL" "$REPO/skills/agentspace-update/versions/v1.7.1/agents-md-full.md" "$CL_V100" <<'PYEOF' || fail "changelog <-> archived asset <-> v1.0.0 history cross-check failed"
import sys

def bullet_lines(path):
    return [l.strip() for l in open(path, encoding="utf-8").read().splitlines()
            if l.strip().startswith("- **[MUST] 并行工作区约定**")]

cl_path, full_path, v100_path = sys.argv[1], sys.argv[2], sys.argv[3]
conv = bullet_lines(full_path)
if len(conv) != 1:
    sys.exit(f"archived v1.7.1 asset convention line count = {len(conv)}")
conv = conv[0]
cl = open(cl_path, encoding="utf-8").read()
conv_cl = bullet_lines(cl_path)
if len(conv_cl) != 1:
    sys.exit(f"changelog convention line count = {len(conv_cl)}")
if conv_cl[0] != conv:
    sys.exit("changelog replacement text is not the archived v1.7.1 asset convention line verbatim")
if "**AGENTS.md (step 8b" not in cl:
    sys.exit("changelog misses the AGENTS.md step 8b marker")
ANCHOR = "- **[MUST] 并行工作区约定**: 多 plan 并行开发走 agentspace-parallel skill(PR-like 本地泳道)。"
if ANCHOR not in cl:
    sys.exit("changelog misses the replaced-line anchor")
v100 = bullet_lines(v100_path)
if len(v100) != 1:
    sys.exit(f"v1.0.0 archive convention line count = {len(v100)}")
if not v100[0].startswith(ANCHOR):
    sys.exit("v1.0.0 line does not extend the v1.7.0 old-line anchor")
print("G OK")
PYEOF

rm -rf "$SB" "$TMP"
echo "PASS t41"
