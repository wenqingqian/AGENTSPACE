#!/usr/bin/env bash
# t48: module emptiness and ledger-shape safety — the predicates the removal
# paths rely on, and the bookkeeping a kept module leaves behind:
#   - as_content_rows counts real table rows and fails closed (prose, compact
#     rows, indented tables, unclosed comments, CRLF, a second table, an
#     unreadable file)
#   - retire-module / optional-module.sh disable keep a module that holds a
#     symlink, an empty run directory or a .gitkeep-only subtree, and remove a
#     truly empty one; a directory that survives the check keeps its entry file
#   - a module kept with only one half (entry or directory) is green in doctor
#   - as_insert_row survives CRLF, trailing blanks and a missing section
#   - relocate stages files, never a directory, so `git add -- <manifest>`
#     never refuses the list
#   - retire-module --dry-run previews a kept module without writing
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t48)"
WS="$SB/AGENTSPACE"
UPD="$REPO/skills/agentspace-update/scripts"
LIB="$WS/scripts/lib.sh"
TMP="$(mktemp -d /tmp/as-test-t48-XXXXXX)" || fail "mktemp"
gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
tag_head() { gc tag -f pre-update-v1.6.1 >/dev/null; }

# --- 1. the row counter: exact integers, fails closed --------------------------
rows() { UL_PROJECT_ROOT="$SB" bash -c '. "$1"; as_content_rows "$2"' _ "$LIB" "$1"; }
f="$TMP/rows.md"
printf '# T\n\n## S\n\n| 项 | 值 |\n| --- | --- |\n| 容器 | <!-- ph --> |\n' > "$f"
[ "$(rows "$f")" = 0 ] || fail "a placeholder-only table must count 0"
printf '# T\n\n## S\n\n| 项 | 值 |\n| --- | --- |\n| cifar10 | 10 类 |\n' > "$f"
[ "$(rows "$f")" = 1 ] || fail "one real row must count 1"
printf '# T\n\n## S\n\n| 名称 | 说明 | 来源 | 链接 |\n| --- | --- | --- | --- |\n|cifar10|10 类|官网|[l](data/cifar10)|\n' > "$f"
[ "$(rows "$f")" -ge 1 ] || fail "a compact row must count as content (fail closed)"
printf '# T\n\n## S\n\n| 名称 | 说明 |\n| --- | --- |\n \| cifar10 \| 10 类 \|\n' > "$f"
[ "$(rows "$f")" -ge 1 ] || fail "an indented row must count as content"
printf '# T\n\n## S\n\n- cifar10 放在 /data/shared\n' > "$f"
[ "$(rows "$f")" -ge 1 ] || fail "prose must count as content (fail closed)"
printf '# T\n\n## S\n\n| 名称 | 说明 |\n| --- | --- |\n| cifar10 | <!-- 未闭合\n' > "$f"
[ "$(rows "$f")" -ge 1 ] || fail "an unclosed comment must count as content"
printf '# T\r\n\r\n## S\r\n\r\n| 项 | 值 |\r\n| --- | --- |\r\n| 容器 | <!-- ph --> |\r\n' > "$f"
[ "$(rows "$f")" = 0 ] || fail "a CRLF placeholder table must count 0"
printf '# T\r\n\r\n## S\r\n\r\n| 项 | 值 |\r\n| --- | --- |\r\n| 有 | 内容 |\r\n' > "$f"
[ "$(rows "$f")" = 1 ] || fail "a CRLF row must count 1"
printf '# T\n\n## S\n\n| a | b |\n| --- | --- |\n\n### Sub\n\n| c | d |\n| --- | --- |\n' > "$f"
[ "$(rows "$f")" = 0 ] || fail "a second empty table must count 0"
printf '# T\n\n## S\n\n| a | b |\n| --- |\n| x | y |\n' > "$f"
[ "$(rows "$f")" -ge 1 ] || fail "a separator without a trailing pipe must not hide the row"
cp "$f" "$TMP/unreadable.md" && chmod 000 "$TMP/unreadable.md"
if UL_PROJECT_ROOT="$SB" bash -c '. "$1"; as_content_rows "$2"' _ "$LIB" "$TMP/unreadable.md" >/dev/null 2>&1; then
  fail "an unreadable entry file must fail, not read as empty"
fi
chmod 644 "$TMP/unreadable.md"

# --- 2. retire-module / disable: entries count, directories are never rm -rf'd
mod() { bash "$UPD/update-assets.sh" "$SB" "$@"; }
bash "$WS/scripts/optional-module.sh" enable data >/dev/null || fail "enable data failed"
mkdir -p "$TMP/shared" && printf 'x\n' > "$TMP/shared/cifar10"
ln -s "$TMP/shared/cifar10" "$WS/data/cifar10"
tag_head
OUT="$(mod retire-module data 2>&1)" || fail "retire-module on a symlink-only module must succeed: $OUT"
assert_output_contains "$OUT" "kept data (holds content"
[ -L "$WS/data/cifar10" ] || fail "the symlink in data/ was lost"
[ -f "$WS/data.md" ] || fail "the entry file of a kept module was removed"
assert_contains "$WS/register.md" "| data |"
rm -f "$WS/data/cifar10"
OUT="$(mod retire-module data 2>&1)" || fail "retire-module on the now-empty data must succeed: $OUT"
assert_output_contains "$OUT" "retired data"
[ ! -e "$WS/data" ] && [ ! -e "$WS/data.md" ] || fail "an empty module must be retired"

# a .gitkeep-only subtree is content (an exp with no configs yet); the id is
# built at runtime — the realized-literal guard scans this file too
EXP="$(printf 'exp_%04d' 1)"
mkdir -p "$WS/examples/exp_spec/$EXP" && touch "$WS/examples/exp_spec/$EXP/.gitkeep"
tag_head
OUT="$(mod retire-module examples 2>&1)" || fail "retire-module examples failed: $OUT"
assert_output_contains "$OUT" "kept examples (holds content"
[ -d "$WS/examples/exp_spec/$EXP" ] || fail "the .gitkeep-only subtree was deleted"

# an empty run directory is content for the data module
OUT="$(bash "$WS/scripts/optional-module.sh" enable data 2>&1)" || fail "enable data: $OUT"
mkdir -p "$WS/data/runs/r1"
tag_head
OUT="$(bash "$WS/scripts/optional-module.sh" disable data 2>&1)" && fail "disable must refuse a module holding data/runs" || true
assert_output_contains "$OUT" "refusing to disable data"
assert_output_contains "$OUT" "data/runs"
[ -f "$WS/data.md" ] && [ -d "$WS/data/runs/r1" ] || fail "a refused disable removed something"

# --- 3. a one-half module is green in doctor (--adopt creates nothing) --------
rm -rf "$WS/data"
gc checkout HEAD -- data.md 2>/dev/null || true
bash "$WS/scripts/optional-module.sh" disable data >/dev/null 2>&1 || true
mkdir -p "$WS/plots" && printf 'plot\n' > "$WS/plots/plot.py"
OUT="$(bash "$WS/scripts/register-module.sh" --adopt plots "kept by migration" 2>&1)" || fail "adopt plots: $OUT"
gc add -A >/dev/null && gc commit -qm "plots adopted" >/dev/null
DR="$(bash "$WS/scripts/doctor.sh" 2>&1)" && : || fail "doctor must accept a registered module that keeps one half:
$DR"
assert_output_contains "$DR" "Workspace consistent"
python3 - "$WS/register.md" <<'EOF'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
assert "| plots |" in s
assert "[plots.md](plots.md)" not in s      # directory-only module: the link cell is "-"
EOF

# --- 4. as_insert_row: CRLF, trailing blanks, missing section, no separator --
ins() { UL_PROJECT_ROOT="$SB" bash -c '. "$1"; AS_TMPDIR="$5"; as_insert_row "$2" "$3" "$4"' _ "$LIB" "$@" "$WS"; }
printf '# R\r\n\r\n## Registered modules\r\n\r\n| Module | Purpose | Entry | Registered |\r\n| --- | --- | --- | --- |\r\n' > "$TMP/reg-crlf.md"
ins "$TMP/reg-crlf.md" "Registered modules" "| plots | plotting | [plots.md](plots.md) | 2026-01-01 |" || fail "as_insert_row on CRLF failed"
grep -q $'^| plots |.*\r$' "$TMP/reg-crlf.md" || fail "the inserted CRLF row lost its CR"
printf '# R\n\n## Registered modules   \n\n| Module | Purpose | Entry | Registered |\n| --- | --- | --- | --- |\n' > "$TMP/reg-blank.md"
ins "$TMP/reg-blank.md" "Registered modules" "| plots | plotting | [plots.md](plots.md) | 2026-01-01 |" || fail "as_insert_row on a trailing-blank heading failed"
assert_contains "$TMP/reg-blank.md" "| plots |"
printf '# R\n\n## Other\n\n| a | b |\n| --- | --- |\n' > "$TMP/reg-missing.md"
if ins "$TMP/reg-missing.md" "Registered modules" "| plots | x | - | d |" >/dev/null 2>&1; then fail "a missing section must fail"; fi
printf '# R\n\n## Registered modules\n\n| Module | Purpose |\n| plots | x |\n' > "$TMP/reg-nosep.md"
if ins "$TMP/reg-nosep.md" "Registered modules" "| plots | x | - | d |" >/dev/null 2>&1; then fail "a table without a separator row must fail"; fi

# --- 5. relocate stages files only -------------------------------------------
printf 'tracked\n' > "$WS/notes/reloc-a.md"
gc add -- notes/reloc-a.md >/dev/null && gc commit -qm "tracked fixture" >/dev/null
mkdir -p "$WS/data" && printf 'ignored\n' > "$WS/data/reloc-b.bin"
tag_head
OUT="$(mod relocate data data-renamed 2>&1)" || fail "relocate of an ignored directory failed: $OUT"
assert_output_contains "$OUT" "relocated data -> data-renamed"
assert_output_not_contains "$OUT" "CHANGED data-renamed"
[ -d "$WS/data-renamed" ] || fail "the ignored directory was not moved"
OUT="$(mod relocate notes notes-renamed 2>&1)" || fail "relocate of a tracked directory failed: $OUT"
assert_output_contains "$OUT" "CHANGED notes/reloc-a.md"
assert_output_contains "$OUT" "CHANGED notes-renamed/reloc-a.md"
if printf '%s\n' "$OUT" | grep -qx 'CHANGED notes-renamed'; then
  fail "relocate printed the destination directory as a CHANGED path"
fi
gc add -A >/dev/null && gc commit -qm "relocated" >/dev/null

# --- 6. retire-module --dry-run previews a kept module ------------------------
bash "$WS/scripts/optional-module.sh" enable utils >/dev/null || fail "enable utils failed"
printf 'tool\n' > "$WS/utils/plot.py"
tag_head
before="$(md5 -q "$WS/register.md" 2>/dev/null || md5sum "$WS/register.md" | cut -d' ' -f1)"
OUT="$(mod retire-module utils --dry-run 2>&1)" || fail "dry-run retire-module on a kept module must not die: $OUT"
assert_output_contains "$OUT" "DRY-RUN kept utils"
assert_output_contains "$OUT" "would register in register.md"
after="$(md5 -q "$WS/register.md" 2>/dev/null || md5sum "$WS/register.md" | cut -d' ' -f1)"
[ "$before" = "$after" ] || fail "--dry-run wrote to register.md"
rm -f "$WS/utils/plot.py"
gc add -A >/dev/null && gc commit -qm "utils enabled" >/dev/null
HINT="$(bash "$WS/scripts/optional-module.sh" disable utils --no-commit 2>&1)" || fail "disable utils: $HINT"
# the [MUST] hint must survive the removal (git add -A <entry>), never name a
# path that no longer exists without -A
CMD="$(printf '%s\n' "$HINT" | sed -n 's/^  \(git .*\) && git .*commit .*$/\1/p')"
[ -n "$CMD" ] || fail "disable utils printed no git add command: $HINT"
eval "$CMD" >/dev/null 2>&1 || fail "the printed disable hint command fails: $CMD"
git -C "$WS" status --porcelain | grep -q '^D  utils.md' || fail "the disable hint did not stage the removal"

# --- 7. relocate stages tracked and untracked-unignored files, never a dir ---
mkdir -p "$WS/notes/mixdir"
printf 'tracked\n' > "$WS/notes/mixdir/a.md"
gc add -- notes/mixdir/a.md >/dev/null && gc commit -qm "mixed fixture" >/dev/null
printf 'untracked\n' > "$WS/notes/mixdir/b.md"
tag_head
OUT="$(mod relocate notes/mixdir notes/mixdir2 2>&1)" || fail "relocate of a mixed directory failed: $OUT"
assert_output_contains "$OUT" "CHANGED notes/mixdir2/a.md"
assert_output_contains "$OUT" "CHANGED notes/mixdir2/b.md"     # untracked-unignored destination
assert_output_contains "$OUT" "CHANGED notes/mixdir/a.md"      # tracked deletion
assert_output_not_contains "$OUT" "CHANGED notes/mixdir/b.md"  # nothing to cancel: it was untracked
MAN="$(printf '%s\n' "$OUT" | sed -n 's/^CHANGED //p')"
[ -n "$MAN" ] || fail "relocate printed no CHANGED lines"
printf '%s\n' "$MAN" | while IFS= read -r f; do
  [ -n "$f" ] || continue
  [ ! -d "$WS/$f" ] || fail "the manifest names a directory: $f"
done
# shellcheck disable=SC2086
(cd "$WS" && git add -- $MAN) >/dev/null 2>&1 || fail "git add refused the relocate manifest"
gc commit -qm "relocated mixed" >/dev/null

# --- 8. retire-module refreshes the inherited register example line ----------
python3 - "$WS/register.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("> Example: <module>.md + <module>/ holds the module's entry index and content.",
              "> Example: widgets.md + widgets/ carries the old example.\n> Example: examples.md + examples/ stays untouched.")
open(p, "w", encoding="utf-8").write(s)
EOF
mkdir -p "$WS/widgets"
tag_head
OUT="$(mod retire-module widgets 2>&1)" || fail "retire-module widgets: $OUT"
assert_output_contains "$OUT" "retired widgets"
assert_contains "$WS/register.md" "> Example: <module>.md + <module>/"
assert_not_contains "$WS/register.md" "widgets.md"
assert_contains "$WS/register.md" "> Example: examples.md + examples/ stays untouched."   # control line untouched

# --- 9b. rename-schema scopes status cells to bookkeeping rows --------------
printf '# Data 公用数据\n\n# Utils 复用工具\n\n| build | 完成 |\n| 0001 | x | 完成 |\n\n## Result\n\n## 结果\n' > "$WS/notes/user-cells.md"
gc add -A >/dev/null && gc commit -qm "schema cell fixture" >/dev/null
tag_head
OUT="$(mod rename-schema 2>&1)" || fail "rename-schema on the cell fixture: $OUT"
assert_contains "$WS/notes/user-cells.md" "| build | 完成 |"       # user free-text cell untouched
assert_contains "$WS/notes/user-cells.md" "| 0001 | x | done |"    # bookkeeping row migrated
assert_contains "$WS/notes/user-cells.md" "# Data shared datasets"  # entry H1s follow the schema
assert_contains "$WS/notes/user-cells.md" "# Utils reusable tools"
python3 - "$WS/notes/user-cells.md" <<'PYCELL'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
assert s.count("## Result") == 1 and "## 结果" in s, s   # an existing target is never duplicated
PYCELL
assert_output_contains "$OUT" "skipped duplicate target heading"
OUT="$(mod rename-schema 2>&1)" || fail "second rename-schema: $OUT"
assert_output_contains "$OUT" "nothing"

# --- 9. seed is top-level only and never installs AGENTS.md ------------------
OUT="$(mod seed env.md 2>&1)" || fail "seed env.md: $OUT"
assert_output_contains "$OUT" "already env.md"
if OUT="$(mod seed AGENTS.md 2>&1)"; then fail "seed AGENTS.md must be refused"; fi
assert_output_contains "$OUT" "sync-agents-md"
if OUT="$(mod seed deep/file.md 2>&1)"; then fail "seed of a nested path must be refused"; fi

rm -rf "$SB" "$TMP"
echo "PASS t48"
