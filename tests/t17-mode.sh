#!/usr/bin/env bash
# t17: agentspace-mode — hybrid default / standalone switch, AGENTS.md mode
# block maintenance (scripts-only, incl. legacy insert path), whitelist
# add/list/deny (trailing-slash normalization, no false "removed"), doctor
# [13] standalone external-ref discipline (large auto-exempt via --fix AND
# via switch, small report-only, relative-symlink escape detection, internal
# refs not flagged, URL/prose not flagged, whitelist hygiene), hybrid = check
# skipped entirely.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t17)"
# same canonicalize as as_external_refs (/tmp -> /private/tmp), so the path spelling matches
SB="$(cd -P "$SB" 2>/dev/null && pwd -P)"
WS="$SB/AGENTSPACE"
MODE="$WS/scripts/mode.sh"
EXT_RAW="$(mktemp -d /tmp/as-t17-ext-XXXXXX)"
# normalize /tmp -> /private/tmp — same canonicalize as as_external_refs, so the path spelling matches
EXT="$(cd -P "$EXT_RAW" 2>/dev/null && pwd -P)"
trap 'rm -rf "$SB" "$EXT_RAW"' EXIT

# --- 0) default hybrid + the insert path (current assets): a block-less workspace under --standalone puts the marker block
#         before ## Project Overview ---
OUT="$(bash "$MODE")"
assert_output_contains "$OUT" "mode: hybrid"
awk '/^## agentspace mode/{f=1; next} f && /^$/{f=0; next} {print}' "$WS/AGENTS.md" > "$WS/AGENTS.md.tmp" && mv "$WS/AGENTS.md.tmp" "$WS/AGENTS.md"
grep -q "## agentspace mode" "$WS/AGENTS.md" && fail "mode block removal failed"
bash "$MODE" --standalone >/dev/null 2>&1
if ! awk '/^## agentspace mode/{found=1} /^## Project Overview/{exit} END{exit !found}' "$WS/AGENTS.md"; then
  fail "mode block not inserted BEFORE ## Project Overview (insert path, current asset)"
fi
grep -A2 "^## agentspace mode" "$WS/AGENTS.md" | grep -q "^standalone$" || fail "standalone value missing after insert"
grep -A3 "^## agentspace mode" "$WS/AGENTS.md" | grep -q "^rules$" || fail "standalone rules marker missing"

# --- 0b) legacy insert path: an old workspace (no marker block, first section heading still in the old spelling
#         ## 项目简介) — --standalone also puts the marker block before ## 项目简介 ---
SB2="$(build_sandbox t17-legacy)" || fail "legacy sandbox"
WS2="$SB2/AGENTSPACE"
# legacy shape: drop the whole marker block (heading + value line + blank), and restore the first heading to the old spelling
awk '/^## agentspace mode/{f=1; next}
     f && $0 !~ /^## / {next}
     {f=0}
     /^## Project Overview[[:space:]]*$/ {print "## 项目简介"; next}
     {print}' "$WS2/AGENTS.md" > "$WS2/AGENTS.md.tmp" && mv "$WS2/AGENTS.md.tmp" "$WS2/AGENTS.md"
grep -q "## agentspace mode" "$WS2/AGENTS.md" && fail "legacy fixture: mode block removal failed"
grep -qx 'hybrid' "$WS2/AGENTS.md" && fail "legacy fixture: mode value line left behind"
[ "$(grep -m1 '^## ' "$WS2/AGENTS.md")" = "## 项目简介" ] || fail "legacy fixture: first section heading is not ## 项目简介"
bash "$WS2/scripts/mode.sh" --standalone >/dev/null 2>&1
if ! awk '/^## agentspace mode/{found=1} /^## 项目简介/{exit} END{exit !found}' "$WS2/AGENTS.md"; then
  fail "mode block not inserted BEFORE ## 项目简介 (legacy insert path)"
fi
grep -A2 "^## agentspace mode" "$WS2/AGENTS.md" | grep -q "^standalone$" || fail "standalone value missing after legacy insert"
grep -A3 "^## agentspace mode" "$WS2/AGENTS.md" | grep -q "^rules$" || fail "standalone rules marker missing after legacy insert"
rm -rf "$SB2"

# --- 1) idempotent + [13] clean when there are no external refs ---
OUT="$(bash "$MODE" --standalone)"
assert_output_contains "$OUT" "already standalone"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[13] standalone external refs"
assert_output_not_contains "$OUT" "external reference not whitelisted"

# --- 2) external-dependency fixture: a large file (1G sparse) + a small file + a relative escape link + an internal link
#         + URL prose (negative: no false positive) ---
dd if=/dev/zero of="$EXT/big.bin" bs=1 seek=1073741824 count=0 2>/dev/null
printf 'tool\n' > "$EXT/small.sh"
printf 'rel\n' > "$SB/ext-rel.txt"
# data/ and utils/ are on-demand modules: enable data before the fixtures
bash "$WS/scripts/optional-module.sh" enable data >/dev/null
mkdir -p "$WS/data"
ln -s "$EXT/big.bin" "$WS/data/big-link"
ln -s "$EXT/small.sh" "$WS/data/small-link"
# v1.8.3: data/ symlinks are runtime data and the [13] scan prunes the data
# trees; plant the relative escape at the workspace root (still scanned).
ln -s "../ext-rel.txt" "$WS/rel-link"               # a relative link escaping the workspace
ln -s "../notes" "$WS/data/in-link"                 # points inside the workspace -> not reported
printf '| big | 大 | 软连接到 %s | [link](data/big-link) |\n' "$EXT/big.bin" >> "$WS/data.md"
printf '| small | 小 | 软连接到 %s | [link](data/small-link) |\n' "$EXT/small.sh" >> "$WS/data.md"
printf '| url | 参考 https://github.com/example/repo | 官网 | [link](data/big-link) |\n' >> "$WS/data.md"
printf '| url2 | 数据 | 下载自 https://example.com/a/b | [link](data/big-link) |\n' >> "$WS/data.md"

OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "external large-file reference not whitelisted"
assert_output_contains "$OUT" "external reference not whitelisted: $EXT/small.sh"
assert_output_contains "$OUT" "external reference not whitelisted: $SB/ext-rel.txt"   # R4: the relative escape is caught
assert_output_not_contains "$OUT" "external reference not whitelisted: $WS/notes"      # R3: an internal link is not reported
assert_output_not_contains "$OUT" "/github.com"                      # R1: a URL in the description column is not scanned
assert_output_not_contains "$OUT" "/example.com"                     # URL scheme removed from the source column

# --- 3) doctor --fix: the large file is auto-whitelisted ([fixed]), the small one is still reported (not automatic) ---
OUT="$(bash "$WS/scripts/doctor.sh" --fix 2>&1 || true)"
assert_output_contains "$OUT" "large-file reference auto-whitelisted"
assert_output_contains "$OUT" "external reference not whitelisted: $EXT/small.sh"
[ "$(printf '%s\n' "$OUT" | grep -c '\[fixed\] large-file reference auto-whitelisted' || true)" -ge 1 ] || fail "--fix did not whitelist the large ref"
OUT="$(bash "$MODE" --list)"
assert_output_contains "$OUT" "$EXT/big.bin"

# --- 4) whitelist hygiene: small-file entry hint + a stale entry is reported, not deleted + deny normalization/no false positive ---
bash "$MODE" --allow "$EXT/small.sh" >/dev/null 2>&1
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "small-file whitelist entry (needs explicit user confirmation): $EXT/small.sh"
bash "$MODE" --deny "$EXT/small.sh" >/dev/null 2>&1
OUT="$(bash "$MODE" --deny "$EXT/never-existed" 2>&1 || true)"
assert_output_contains "$OUT" "not in whitelist: $EXT/never-existed"   # R7: do not claim removed
printf '%s\n' "$EXT/gone-dir" >> "$WS/.agentspace-whitelist"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "whitelist entry is stale (target missing)"
grep -Fq "$EXT/gone-dir" "$WS/.agentspace-whitelist" || fail "dead entry deleted by doctor"
# R6: trailing-slash entry normalization — --allow 目录条目, --deny 带尾斜杠拼写应能删
bash "$MODE" --allow "$EXT" >/dev/null 2>&1
bash "$MODE" --deny "$EXT/" >/dev/null 2>&1
grep -Fqx "$EXT" "$WS/.agentspace-whitelist" && fail "trailing-slash deny did not remove the entry"

# --- 5) back to hybrid: [13] is skipped entirely ---
bash "$MODE" --hybrid >/dev/null 2>&1
grep -A1 "^## agentspace mode" "$WS/AGENTS.md" | grep -q "^hybrid$" || fail "hybrid block not restored"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "[13] standalone external refs"
assert_output_contains "$OUT" "(hybrid — check disabled)"

# --- 6) auto-exemption on switching: a large-file reference present before the switch -> --standalone auto-whitelists it ---
dd if=/dev/zero of="$EXT/big2.bin" bs=1 seek=1073741824 count=0 2>/dev/null
ln -s "$EXT/big2.bin" "$WS/data/big2-link"
printf '| big2 | 大2 | 软连接到 %s | [link](data/big2-link) |\n' "$EXT/big2.bin" >> "$WS/data.md"
OUT="$(bash "$MODE" --standalone 2>&1 || true)"
assert_output_contains "$OUT" "whitelisted: $EXT/big2.bin"
OUT="$(bash "$MODE" --list)"
assert_output_contains "$OUT" "$EXT/big2.bin"

# --- 7) input normalization: a /tmp spelling under --allow must still hit (real testing found that an unnormalized
#          stored spelling never matches) ---
printf 'x\n' > "$EXT_RAW/small2.sh"
ln -s "$EXT_RAW/small2.sh" "$WS/data/small2-link"
printf '| small2 | 小2 | 软连接到 %s | [link](data/small2-link) |\n' "$EXT_RAW/small2.sh" >> "$WS/data.md"
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "external reference not whitelisted: $EXT/small2.sh"
bash "$MODE" --allow "$EXT_RAW/small2.sh" >/dev/null 2>&1
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_not_contains "$OUT" "external reference not whitelisted: $EXT/small2.sh"

echo "PASS t17"
