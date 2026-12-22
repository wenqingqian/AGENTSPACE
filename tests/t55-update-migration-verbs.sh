#!/usr/bin/env bash
# t55: v2 update boundary — update-assets refuses a 1.x workspace directly when
# the installed assets are 2.0, while a same-major dry-run remains read-only.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t55)"
WS="$SB/AGENTSPACE"
UPD="$REPO/skills/agentspace-update/scripts/update-assets.sh"

gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }

set_marker() {
  python3 - "$WS/.agentspace-version.json" "$WS/.agentspace-architecture.json" "$1" <<'EOF'
import json, sys
for path in sys.argv[1:3]:
    d = json.load(open(path)); d["version"] = sys.argv[3]
    open(path, "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
EOF
  commit_all "marker v$1"
}

# Simulate a 1.x ledger. The v2 update tool must refuse before writing.
set_marker 1.10.0
gc tag -f pre-update-v1.10.0 HEAD >/dev/null
BEFORE="$(git -C "$WS" status --porcelain; git -C "$WS" rev-parse HEAD)"
set +e
OUT="$(bash "$UPD" "$SB" replace 2>&1)"
rc=$?
set -e
[ "$rc" -ne 0 ] || fail "cross-major update-assets replace must refuse"
assert_output_contains "$OUT" "cross-major update from v1.10.0 to v"
assert_output_contains "$OUT" "is unsupported"
AFTER="$(git -C "$WS" status --porcelain; git -C "$WS" rev-parse HEAD)"
[ "$BEFORE" = "$AFTER" ] || fail "cross-major refusal mutated the workspace"

# A current-major dry-run is allowed and writes nothing.
set_marker 2.0.0
gc tag -f pre-update-v2.0.0 HEAD >/dev/null
BEFORE="$(git -C "$WS" status --porcelain; git -C "$WS" rev-parse HEAD)"
OUT="$(bash "$UPD" "$SB" replace --dry-run 2>&1)" || fail "same-major dry-run failed: $OUT"
AFTER="$(git -C "$WS" status --porcelain; git -C "$WS" rev-parse HEAD)"
[ "$BEFORE" = "$AFTER" ] || fail "dry-run mutated the workspace"

rm -rf "$SB"
echo "PASS t55"
