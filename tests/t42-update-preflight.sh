#!/usr/bin/env bash
# t42: update preflight — the read-only gate in front of every workspace update.
# Covers the direction report (upgrade / current / downgrade), the ledger-repo
# ownership check (no silent fall-through to the host repo), cleanliness and
# in-progress operations, the version marker (absent, invalid), the archive
# chain, symlinked managed destinations, the --scan reference report, and the
# read-only contract: no run may change the workspace or its git state.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t42)"
WS="$SB/AGENTSPACE"
PRE="$REPO/skills/agentspace-update/scripts/update-preflight.sh"
ASSET="$REPO/skills/agentspace-init/assets/agentspace"
TMP="$(mktemp -d /tmp/as-test-t42-XXXXXX)" || fail "mktemp"

read -r V1 OLD TARGET V2 <<< "$(python3 - "$REPO" <<'PY'
import os, sys
d = os.path.join(sys.argv[1], "skills/agentspace-update/versions")
vers = sorted((n[1:] for n in os.listdir(d)
               if n.startswith("v") and os.path.isfile(os.path.join(d, n, "architecture.json"))),
              key=lambda s: tuple(int(x) for x in s.split(".")))
i2 = vers.index("2.0.0")
print(vers[i2 - 3], vers[i2 - 2], vers[i2 - 1], vers[-1])
PY
)"
[ -n "$TARGET" ] && [ -n "$V2" ] || fail "cannot read the archive list"

gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }

set_marker() {  # <version>
  python3 - "$WS/.agentspace-version.json" "$WS/.agentspace-architecture.json" "$1" <<'EOF'
import json, sys
p, a, ver = sys.argv[1], sys.argv[2], sys.argv[3]
d = json.load(open(p))
d["version"] = ver
open(p, "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
ad = json.load(open(a))
ad["version"] = ver
open(a, "w").write(json.dumps(ad, ensure_ascii=False, indent=2) + "\n")
EOF
}

commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }

ws_snapshot() {  # working-tree state + any lock/tmp residue a writer would leave
  git -C "$WS" status --porcelain 2>/dev/null || true
  ls -A "$WS" 2>/dev/null | grep -E '^\.scripts-(lock|tmp)' || true
}

PRE_RC=0
PRE_OUT=""
run_preflight() {  # <args...>; asserts the run is read-only
  local before after
  before="$(ws_snapshot)"
  PRE_RC=0
  PRE_OUT="$(bash "$PRE" "$SB" "$@" 2>&1)" || PRE_RC=$?
  after="$(ws_snapshot)"
  [ "$before" = "$after" ] || fail "preflight modified the workspace: $*"
}

expect_rc() {  # <expected> <cmd...>
  local want="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || fail "expected exit $want, got $rc: $*"
}

# --- A0. cross-major upgrade to 2.0 is refused before any write ------------
set_marker "$TARGET"
commit_all "simulate a workspace at v$TARGET"
run_preflight "$V2"
[ "$PRE_RC" -eq 1 ] || fail "1.x → 2.0 preflight must stop, got $PRE_RC: $PRE_OUT"
assert_output_contains "$PRE_OUT" "cross-major upgrade v$TARGET → v$V2 is unsupported"
assert_output_contains "$PRE_OUT" "PREFLIGHT: STOP"

# --- A. upgrade: GO with the plan keys --------------------------------------
set_marker "$OLD"
commit_all "simulate a workspace at v$OLD"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "upgrade preflight must exit 0, got $PRE_RC: $PRE_OUT"
assert_output_contains "$PRE_OUT" "direction: upgrade"
assert_output_contains "$PRE_OUT" "current_version: $OLD"
assert_output_contains "$PRE_OUT" "target_version: $TARGET"
assert_output_contains "$PRE_OUT" "chain: v$TARGET"
assert_output_contains "$PRE_OUT" "gitignore_user_lines: 0"
assert_output_contains "$PRE_OUT" "PREFLIGHT: GO"
assert_output_not_contains "$PRE_OUT" "blocked:"
assert_output_not_contains "$PRE_OUT" "will_change:"
# the edition is reported in every direction: it decides whether an update
# also has to expand the workspace
assert_output_contains "$PRE_OUT" "edition: full"

# --- B. downgrade: STOP, and no mutation-side check adds noise --------------
run_preflight "$V1"
[ "$PRE_RC" -eq 1 ] || fail "downgrade preflight must exit 1, got $PRE_RC"
assert_output_contains "$PRE_OUT" "direction: downgrade"
assert_output_contains "$PRE_OUT" "downgrade is unsupported"
assert_output_contains "$PRE_OUT" "PREFLIGHT: STOP"

# --- C. equal version, untouched workspace: consistent ----------------------
set_marker "$TARGET"
commit_all "back to the current version"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "already-current preflight must exit 0, got $PRE_RC: $PRE_OUT"
assert_output_contains "$PRE_OUT" "direction: current"
assert_output_contains "$PRE_OUT" "PREFLIGHT: ALREADY-CURRENT (consistent)"
assert_output_not_contains "$PRE_OUT" "light workspace at v"

# --- C2. equal version, customized AGENTS.md: drift is information ------------
# A line inside a managed section and a custom section both belong to the
# workspace: neither makes the current workspace inconsistent. The line is
# reported as drift for the plan; the custom section is not plugin text.
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## User Rules")
s = s[:i] + "## 团队约定\n\n- 代码评审必须两人。\n\n" + s[i:]
j = s.index("## Discipline")
j = s.index("\n", j) + 1
s = s[:j] + "- 本地补充的一条纪律\n" + s[j:]
open(p, "w", encoding="utf-8").write(s)
EOF
commit_all "customized AGENTS.md"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "a customized AGENTS.md must not make the current workspace inconsistent: $PRE_OUT"
assert_output_contains "$PRE_OUT" "PREFLIGHT: ALREADY-CURRENT (consistent)"
assert_output_contains "$PRE_OUT" "managed_drift: - 本地补充的一条纪律"
assert_output_not_contains "$PRE_OUT" "managed_drift: - 代码评审必须两人。"
gc checkout HEAD~1 -- AGENTS.md
commit_all "restore AGENTS.md"

# --- D. equal version with an edited managed script: STOP -------------------
printf '\n# local edit\n' >> "$WS/scripts/mode.sh"
commit_all "local edit of a managed script"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "edited managed script must stop the preflight"
assert_output_contains "$PRE_OUT" "workspace is at v$TARGET but"
assert_output_contains "$PRE_OUT" "scripts/mode.sh"
cp "$ASSET/scripts/mode.sh" "$WS/scripts/mode.sh"
commit_all "restore mode.sh"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "restored workspace must be consistent again: $PRE_OUT"

# --- E. dirty tree: STOP naming each path -----------------------------------
printf '\n<!-- pending edit -->\n' >> "$WS/AGENTS.md"
printf 'scratch\n' > "$WS/untracked-note.txt"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "dirty ledger must stop the preflight"
assert_output_contains "$PRE_OUT" "uncommitted changes"
assert_output_contains "$PRE_OUT" "dirty_path: AGENTS.md"
assert_output_contains "$PRE_OUT" "dirty_path: untracked-note.txt"
gc checkout -- AGENTS.md
rm -f "$WS/untracked-note.txt"

# --- F. symlinked managed directory: STOP ----------------------------------
set_marker "$OLD"
commit_all "older marker before the symlink case"
mv "$WS/templates" "$TMP/templates-real"
ln -s "$TMP/templates-real" "$WS/templates"
commit_all "templates is now a symlink"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "symlinked templates must stop the preflight"
assert_output_contains "$PRE_OUT" "managed path is a symlink"
assert_output_contains "$PRE_OUT" "templates"
rm -f "$WS/templates"
mv "$TMP/templates-real" "$WS/templates"
commit_all "restore templates"
set_marker "$TARGET"
commit_all "back to the current version"

# --- G. no marker: legacy workspace at 0.1.0 with a note --------------------
mv "$WS/.agentspace-version.json" "$TMP/marker.json"
commit_all "legacy workspace without a marker"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "legacy workspace must still be upgradable: $PRE_OUT"
assert_output_contains "$PRE_OUT" "current_version: 0.1.0"
assert_output_contains "$PRE_OUT" "note: no .agentspace-version.json"
assert_output_contains "$PRE_OUT" "direction: upgrade"
assert_output_contains "$PRE_OUT" "PREFLIGHT: GO"
mv "$TMP/marker.json" "$WS/.agentspace-version.json"
commit_all "restore the marker"

# --- H. unparsable marker: STOP -------------------------------------------
set_marker "abc"
commit_all "invalid marker"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "invalid marker must stop the preflight"
assert_output_contains "$PRE_OUT" "not a strict N.N.N version"
set_marker "$TARGET"
commit_all "restore the marker"

# --- I. target without an archive: STOP ------------------------------------
run_preflight "9.9.9"
[ "$PRE_RC" -eq 1 ] || fail "unknown target must stop the preflight"
assert_output_contains "$PRE_OUT" "no architecture archive for target v9.9.9"

# --- J. --scan: per-file counts, immutable hits separated ------------------
# the contract path carries a realized id: built at runtime by the fixture
PLAN_ANCHOR="$(printf 'plan/todo/%04d-anchor/plan.md' 1)"
mkdir -p "$(dirname "$WS/$PLAN_ANCHOR")"
printf 'legacy-token points at the old path\nand legacy-token again\n' > "$WS/notes/legacy-ref.md"
printf 'legacy-token lives in a frozen contract\n' > "$WS/$PLAN_ANCHOR"
commit_all "scan fixtures"
set_marker "$OLD"
commit_all "older marker for the scan run"
run_preflight "$TARGET" --scan legacy-token
[ "$PRE_RC" -eq 0 ] || fail "scan run must not block: $PRE_OUT"
assert_output_contains "$PRE_OUT" "refscan: notes/legacy-ref.md (2)"
assert_output_contains "$PRE_OUT" "refscan_immutable: $PLAN_ANCHOR (1)"
assert_output_contains "$PRE_OUT" "refscan_total: 3"
# an untracked file carrying the token is scanned the same way: a reference
# created by the update itself is part of the census
printf 'legacy-token referenced from an untracked note\n' > "$WS/notes/untracked-ref.md"
run_preflight "$TARGET" --scan legacy-token
[ "$PRE_RC" -eq 1 ] || fail "a dirty tree must still stop the scan run: $PRE_OUT"
assert_output_contains "$PRE_OUT" "refscan: notes/untracked-ref.md (1)"
assert_output_contains "$PRE_OUT" "refscan_total: 4"
assert_output_contains "$PRE_OUT" "dirty_path: notes/untracked-ref.md"
rm -f "$WS/notes/untracked-ref.md"
run_preflight "$TARGET" --scan legacy-token
[ "$PRE_RC" -eq 0 ] || fail "scan run must not block: $PRE_OUT"
assert_output_contains "$PRE_OUT" "refscan_total: 3"
set_marker "$TARGET"
commit_all "restore the marker"
rm -f "$WS/notes/legacy-ref.md" "$WS/$PLAN_ANCHOR"
rmdir "$(dirname "$WS/$PLAN_ANCHOR")"
commit_all "drop scan fixtures"

# --- K. usage errors ------------------------------------------------------
expect_rc 3 bash "$PRE"
expect_rc 3 bash "$PRE" "$SB"
expect_rc 3 bash "$PRE" "$SB" "$TARGET" --scan

# --- L. not a workspace ---------------------------------------------------
OUT_RC=0
OUT="$(bash "$PRE" "$TMP" "$TARGET" 2>&1)" || OUT_RC=$?
[ "$OUT_RC" -eq 1 ] || fail "a directory without AGENTSPACE/ must stop the preflight"
assert_output_contains "$OUT" "not an AGENTSPACE workspace"
assert_output_contains "$OUT" "PREFLIGHT: STOP"

# --- M. ledger .git removed inside a host repo: the fall-through is named --
mv "$WS/.git" "$TMP/ws-git"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "missing ledger repo must stop the preflight"
assert_output_contains "$PRE_OUT" "ledger has no git repository of its own"
assert_output_contains "$PRE_OUT" "git falls through to"
assert_output_contains "$PRE_OUT" "PREFLIGHT: STOP"
mv "$TMP/ws-git" "$WS/.git"

# --- N. host repo that does not ignore AGENTSPACE/ is only a warning ------
printf '/worktrees/\n' > "$SB/.gitignore"
git -C "$SB" -c user.name=test -c user.email=test@test add .gitignore >/dev/null
git -C "$SB" -c user.name=test -c user.email=test@test commit -qm "unshield agentspace" >/dev/null
run_preflight "$V1"
assert_output_contains "$PRE_OUT" "does not ignore AGENTSPACE"

# --- N2. parallel lane locks live at the PROJECT root: a warning -----------
mkdir -p "$SB/.locks/ledger"
run_preflight "$TARGET"
assert_output_contains "$PRE_OUT" "parallel lane locks present"
assert_output_contains "$PRE_OUT" "$SB/.locks/"
assert_output_not_contains "$PRE_OUT" "blocked:"
rmdir "$SB/.locks/ledger" "$SB/.locks"
run_preflight "$TARGET"
assert_output_not_contains "$PRE_OUT" "parallel lane locks"

# --- O. untracked files are seen even when status.showUntrackedFiles=no ----
# A performance config that hides untracked files from git status must not
# hide them from the cleanliness gate: the rollback's git clean would remove
# them regardless of the config.
set_marker "$OLD"
commit_all "older marker before the untracked-config case"
printf 'precious\n' > "$WS/notes/precious.txt"
git -C "$WS" config status.showUntrackedFiles no
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "an untracked file must stop the preflight even with status.showUntrackedFiles=no: $PRE_OUT"
assert_output_contains "$PRE_OUT" "dirty_path: notes/precious.txt"
assert_output_contains "$PRE_OUT" "PREFLIGHT: STOP"
git -C "$WS" config --unset status.showUntrackedFiles
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "the untracked file must still stop the preflight without the config: $PRE_OUT"
assert_output_contains "$PRE_OUT" "dirty_path: notes/precious.txt"
rm -f "$WS/notes/precious.txt"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "removing the file must restore GO: $PRE_OUT"
assert_output_contains "$PRE_OUT" "PREFLIGHT: GO"

# --- P. .git as a gitdir file pointing at a foreign repo: STOP -------------
mv "$WS/.git" "$TMP/ws-git"
mkdir -p "$TMP/foreign"
git -C "$TMP/foreign" init -q -b main
git -C "$TMP/foreign" -c user.name=test -c user.email=test@test commit -qm root --allow-empty >/dev/null
printf 'gitdir: %s/.git\n' "$TMP/foreign" > "$WS/.git"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 1 ] || fail "a foreign gitdir file must stop the preflight: $PRE_OUT"
assert_output_contains "$PRE_OUT" "ledger .git does not belong to the ledger"
assert_output_contains "$PRE_OUT" "PREFLIGHT: STOP"
rm -f "$WS/.git"

# --- Q. a genuine linked worktree: still GO --------------------------------
git clone -q --no-hardlinks "$TMP/ws-git" "$TMP/wtrepo"
git -C "$TMP/wtrepo" worktree add -q --detach "$TMP/wt-link"
mv "$TMP/wt-link/.git" "$WS/.git"
# the back-link must carry the ledger's PHYSICAL path (preflight resolves
# symlinks; on macOS /tmp is a symlink to /private/tmp)
printf '%s/.git\n' "$(cd -P "$WS" && pwd -P)" > "$TMP/wtrepo/.git/worktrees/wt-link/gitdir"
run_preflight "$TARGET"
[ "$PRE_RC" -eq 0 ] || fail "a genuine linked worktree must stay GO: $PRE_OUT"
assert_output_contains "$PRE_OUT" "PREFLIGHT: GO"
assert_output_not_contains "$PRE_OUT" "blocked:"
rm -f "$WS/.git"
mv "$TMP/ws-git" "$WS/.git"

set_marker "$TARGET"
commit_all "back to the current version"

rm -rf "$SB" "$TMP"
echo "PASS t42"
