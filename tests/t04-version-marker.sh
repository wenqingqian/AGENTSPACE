#!/usr/bin/env bash
# t04: version marker mechanics — update-version.sh takes the project root as an
# explicit first argument (the upward cwd walk is gone), preserves installedAt
# and refreshes lastUpdatedAt on update, creates the file with installedAt=today
# when it is missing (v0.1.0-era workspace, first update), refuses to lower the
# recorded version, rejects an invalid version, and keeps the old one-argument
# invocation a usage error.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t04)"
VERSION_FILE="$SB/AGENTSPACE/.agentspace-version.json"
UPDATE_SH="$REPO/skills/agentspace-update/scripts/update-version.sh"

expect_rc() {  # <expected> <cmd...>
  local want="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || fail "expected exit $want, got $rc: $*"
}

field() {  # <json-file> -> "version installedAt lastUpdatedAt"
  python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d['version'], d['installedAt'], d['lastUpdatedAt'])" "$1"
}

# Versions above the sandbox marker: the writer never lowers a workspace.
CUR="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['version'])" "$VERSION_FILE")"
MAJ="${CUR%%.*}"
REST="${CUR#*.}"
MIN="${REST%%.*}"
PAT="${CUR##*.}"
NEW1="$MAJ.$MIN.$((PAT + 1))"
NEW2="$MAJ.$MIN.$((PAT + 2))"
NEW3="$MAJ.$MIN.$((PAT + 3))"
NEW4="$MAJ.$MIN.$((PAT + 4))"
LOWER="$((MAJ - 1)).$MIN.$PAT"

# pin a past installedAt to prove preservation
python3 - "$VERSION_FILE" <<'EOF'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["installedAt"] = "2026-01-01"
open(p, "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
EOF

# explicit project root: installedAt preserved, lastUpdatedAt refreshed
assert_ok bash "$UPDATE_SH" "$SB" "$NEW1"
V="$(field "$VERSION_FILE")"
[ "$V" = "$NEW1 2026-01-01 $(date +%F)" ] || fail "unexpected version file after update: $V"

# missing file (v0.1.0 era) → created with installedAt = today
rm "$VERSION_FILE"
assert_ok bash "$UPDATE_SH" "$SB" "$NEW2"
python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['version']=='$NEW2' and d['installedAt']=='$(date +%F)', d" "$VERSION_FILE" \
  || fail "missing-file creation path failed"

# invocation from a subdirectory: the explicit root decides, not the cwd
(cd "$SB/AGENTSPACE/plan" && assert_ok bash "$UPDATE_SH" "$SB" "$NEW3")
V="$(field "$VERSION_FILE")"
case "$V" in
  "$NEW3"\ *) ;;
  *) fail "explicit-root update from a subdirectory failed: $V" ;;
esac

# create path from a subdirectory too (legacy workspace, no marker at all)
rm "$VERSION_FILE"
(cd "$SB/AGENTSPACE/plan" && assert_ok bash "$UPDATE_SH" "$SB" "$NEW4")
python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['version']=='$NEW4' and d['installedAt']=='$(date +%F)', d" "$VERSION_FILE" \
  || fail "legacy create path via subdir failed"

# a lower version is refused and the marker is left untouched
before="$(cat "$VERSION_FILE")"
expect_rc 1 bash "$UPDATE_SH" "$SB" "$LOWER"
[ "$(cat "$VERSION_FILE")" = "$before" ] || fail "refused downgrade still rewrote the marker"

# the old one-argument form is a usage error (exit 3), and nothing is written
expect_rc 3 bash "$UPDATE_SH" "$NEW4"
(cd "$SB" && expect_rc 3 bash "$UPDATE_SH" "$NEW4")
[ "$(cat "$VERSION_FILE")" = "$before" ] || fail "usage error still rewrote the marker"

# invalid versions are refused
expect_rc 1 bash "$UPDATE_SH" "$SB" 1.2
expect_rc 1 bash "$UPDATE_SH" "$SB" abc
expect_rc 1 bash "$UPDATE_SH" "$SB" "v$NEW4"
[ "$(cat "$VERSION_FILE")" = "$before" ] || fail "invalid version still rewrote the marker"

# a root without AGENTSPACE/scripts is refused
expect_rc 1 bash "$UPDATE_SH" "$SB/AGENTSPACE/plan" "$NEW4"

rm -rf "$SB"
echo "PASS t04"
