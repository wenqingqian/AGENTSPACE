#!/usr/bin/env bash
# t46: as_set_row_cells — the one row rewriter behind every transition script
# (complete-plan, close-iteration, start/complete/reopen-exp, activate/retire
# base-plan). It rewrites exactly the named cells of exactly the named row:
# the rest of the file stays byte-identical, an escaped pipe in any cell never
# shifts a column, texts travel unescaped, an empty text blanks the cell, and
# every refusal (unknown row, non-numeric column, more than six cells, no
# cell at all) leaves the file untouched.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t46)"
WS="$SB/AGENTSPACE"
F="$WS/t46-rows.md"
LIB="$WS/scripts/lib.sh"

# the base id is built at runtime: a literal realized id in the tree would
# trip the commit gate and verify-release [12]
BID="$(printf 'base:%04d' 1)"
fixture() {  # <state of row 0002: title|status|date|result> — the rest of the table is constant
  cat <<EOF
# fixture

## Rows

| ID | 计划 | 状态 | 日期 | 结果 | 链接 |
| --- | --- | --- | --- | --- | --- |
| 0001 | plain title | todo |  |  | [a](a.md) |
| 0002 | $1 |
| $BID | anchor direction | 待审核 |  |  | [c](c.md) |
| 0010 | 0001 is a prefix of me | todo |  |  | [d](d.md) |
EOF
}
fixture 'piped a\|b title | todo |  | old \| result | [b](b.md)' > "$F"
ORIG="$(cat "$F")"

# the helper as a transition script uses it: the workspace's own lib, the
# lock taken first (it owns the temp directory); the subshell exit releases it
call() { (AS_ROOT="$WS"; . "$LIB"; as_lock; as_set_row_cells "$F" "$@"); }
restore() { printf '%s\n' "$ORIG" > "$F"; }

# --- 1. named cells rewritten, everything else byte-identical -----------------
call 0002 "row missing" "4=doing" "5=2026-11-25" "6=new \| result"
EXPECT="$(fixture 'piped a\|b title | doing | 2026-11-25 | new \| result | [b](b.md)')"
[ "$(cat "$F")" = "$EXPECT" ] || fail "row 0002 not rewritten exactly:
$(cat "$F")"

# the escaped pipe in the untouched title cell survived, and the id pattern
# did not touch the row whose id merely starts with the same digits
assert_contains "$F" 'piped a\|b title | doing'
assert_contains "$F" '| 0010 | 0001 is a prefix of me | todo |'
restore

# --- 2. an empty text blanks the cell ----------------------------------------
call 0002 "row missing" "5=" "6="
assert_contains "$F" '| 0002 | piped a\|b title | todo |  |  | [b](b.md) |'
restore

# --- 3. base rows and six cells in one call ($2 … $7, the last writable) ----------------------------------
call "$BID" "row missing" "2=$BID" "3=anchor \| direction" "4=生效" "5=d" "6=r" "7=l"
assert_contains "$F" "| $BID | anchor \| direction | 生效 | d | r | l |"
assert_contains "$F" '| 0001 | plain title | todo |  |  | [a](a.md) |'
restore

# --- 4. a text with its own "=" is kept whole --------------------------------
call 0001 "row missing" "5=a=b = c"
assert_contains "$F" '| 0001 | plain title | todo | a=b = c |  | [a](a.md) |'
restore

# --- 5. refusals: non-zero, the caller's message, file untouched -------------
refuse() {  # <expected message fragment> <args...>
  local want="$1" rc=0 out
  shift
  out="$(call "$@" 2>&1)" || rc=$?
  [ "$rc" -ne 0 ] || fail "expected a refusal: $*"
  assert_output_contains "$out" "$want"
  [ "$(cat "$F")" = "$ORIG" ] || fail "a refused call changed the file: $*"
}
refuse "row missing" 9999 "row missing" "4=x"
refuse "row missing" 0001x "row missing" "4=x"
refuse "no <column>=<text>" 0001 "row missing"
refuse "column must be numeric" 0001 "row missing" "status=doing"
refuse "at most 6 cells" 0001 "row missing" "2=a" "3=a" "4=a" "5=a" "6=a" "7=a" "8=a"

# no residue under the workspace's temp directory
for d in "$WS"/.scripts-tmp.*; do
  [ -e "$d" ] && fail "temp dir left behind: $d"
done

rm -rf "$SB"
echo "PASS t46"
