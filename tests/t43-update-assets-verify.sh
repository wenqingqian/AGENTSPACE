#!/usr/bin/env bash
# t43: update-assets + update-verify — the deterministic, safety-critical half
# of the update flow: asset replacement (byte-identical restore, dry-run
# no-write), the .gitignore managed/user split (pre-marker migration and
# marker-preserving), the rollback-tag and symlink refusals, relocate /
# rewrite-path / prune / expand-light, rollback to the pre-update tag, the
# explicit-root version writer, and the post-update verifier (PASS on
# convergence, FAIL on every drift the verifier owns: managed files, markers,
# workspace-owned AGENTS.md sections — the three user-owned ones and custom
# ones — links, retired tokens).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

SB="$(build_sandbox t43)"
WS="$SB/AGENTSPACE"
ASSET="$REPO/skills/agentspace-init/assets/agentspace"
UPD="$REPO/skills/agentspace-update/scripts"
VERSIONS="$REPO/skills/agentspace-update/versions"
TAG="pre-update-v1.6.1"
TMP="$(mktemp -d /tmp/as-test-t43-XXXXXX)" || fail "mktemp"

TARGET="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['version'])" "$ASSET/.agentspace-version.json")"
[ -n "$TARGET" ] || fail "cannot read the workspace version"
W1="$(python3 - "$REPO" "$TARGET" <<'PY'
import os, sys
d = os.path.join(sys.argv[1], "skills/agentspace-update/versions")
vers = sorted((n[1:] for n in os.listdir(d)
               if n.startswith("v") and os.path.isfile(os.path.join(d, n, "architecture.json"))),
              key=lambda s: tuple(int(x) for x in s.split(".")))
older = [v for v in vers if tuple(int(x) for x in v.split(".")) < tuple(int(x) for x in sys.argv[2].split("."))]
print(older[-1])
PY
)"
[ -n "$W1" ] || fail "cannot read an older archive version"

MARKER="# ---- agentspace user region (copied verbatim on update) ----"
# plan contract paths carry a realized id; the fixture builds the path at runtime
PLAN_ANCHOR="$(printf 'plan/todo/%04d-anchor/plan.md' 1)"
mkdir -p "$WS/$(dirname "$PLAN_ANCHOR")"

gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }
tag_head() { gc tag -f "$TAG" >/dev/null; }
expect_rc() {  # <expected> <cmd...>
  local want="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || fail "expected exit $want, got $rc: $*"
}
assets() { bash "$UPD/update-assets.sh" "$SB" "$@"; }
gitign() {  # 0 when the workspace .gitignore managed region matches the asset's
  [ "$(awk '{print; if ($0 == ENVIRON["MK"]) exit}' "$WS/.gitignore")" = \
    "$(awk '{print; if ($0 == ENVIRON["MK"]) exit}' "$ASSET/.gitignore")" ]
}
user_region() {  # user region of a .gitignore, verbatim
  awk '$0 == ENVIRON["MK"] { seen = 1; next } seen' "$1"
}

# --- 1. simulate an older workspace and tag the rollback point -------------
printf '\n# older workspace edit\n' >> "$WS/scripts/status.sh"
printf '\n<!-- older workspace edit -->\n' >> "$WS/templates/plan-contract-dev.md"
printf '# user whitelist line\n' >> "$WS/.agentspace-whitelist"
commit_all "simulate an older workspace"
tag_head
wl_before="$(cat "$WS/.agentspace-whitelist")"

# --- 2. replace --dry-run writes nothing ----------------------------------
status_before="$(git -C "$WS" status --porcelain)"
DRY_RC=0
DRY="$(assets replace --dry-run 2>&1)" || DRY_RC=$?
[ "$DRY_RC" -eq 0 ] || fail "replace --dry-run failed: $DRY"
[ "$(git -C "$WS" status --porcelain)" = "$status_before" ] || fail "replace --dry-run changed the workspace"
assert_output_contains "$DRY" "DRY-RUN replaced scripts/status.sh"
assert_output_contains "$DRY" "DRY-RUN replaced templates/plan-contract-dev.md"
if printf '%s\n' "$DRY" | grep -q '^CHANGED '; then
  fail "dry-run printed an unprefixed CHANGED line"
fi
cmp -s "$WS/scripts/status.sh" "$ASSET/scripts/status.sh" && fail "dry-run restored scripts/status.sh"

# --- 3. replace restores the managed set byte-identically ------------------
OUT="$(assets replace 2>&1)"
assert_output_contains "$OUT" "replaced scripts/status.sh"
assert_output_contains "$OUT" "replaced templates/plan-contract-dev.md"
assert_output_contains "$OUT" "same scripts/lib.sh"
assert_output_contains "$OUT" "CHANGED scripts/status.sh"
assert_output_contains "$OUT" "CHANGED templates/plan-contract-dev.md"
cmp -s "$WS/scripts/status.sh" "$ASSET/scripts/status.sh" || fail "scripts/status.sh not restored byte-identically"
cmp -s "$WS/templates/plan-contract-dev.md" "$ASSET/templates/plan-contract-dev.md" || fail "templates/plan-contract-dev.md not restored byte-identically"
python3 -c "import os,sys; assert os.access(sys.argv[1], os.X_OK)" "$WS/scripts/status.sh" \
  || fail "replaced script is not executable"
[ "$(cat "$WS/.agentspace-whitelist")" = "$wl_before" ] || fail "replace touched .agentspace-whitelist"
status_now="$(git -C "$WS" status --porcelain)"
[ "$status_now" = " M scripts/status.sh
 M templates/plan-contract-dev.md" ] || fail "replace touched unexpected paths: $status_now"

# --- 3b. replace surfaces stray files under the managed directories ---------
printf 'stray\n' > "$WS/templates/stray.md"
commit_all "stray managed-dir file"
tag_head
OUT="$(assets replace 2>&1)"
assert_output_contains "$OUT" "unmanaged-present: templates/stray.md"
assert_output_contains "$OUT" "same scripts/lib.sh"
rm -f "$WS/templates/stray.md"
commit_all "drop the stray file"

# --- 4. .gitignore without the marker: managed region + migrated user rules -
cat > "$WS/.gitignore" <<'GIEOF'
# ---- 实验数据: 全量本地保存, 不入 git ----
iterations/*/data/
# latest 软连接: 脚本运行时状态, 契约禁止引用(id 才是引用形态), 不入 git
iterations/latest

# ---- plan run artifacts: local-only, never committed ----
plan/*/*/content/runs/*
!plan/*/*/content/runs/.gitkeep

# ---- 公用数据: 全部不入 git (训练集/模型权重/软连接等) ----
data/

# ---- 其他不由 agent 生成/改动的内容, 按项目需要取消注释/补充 ----
*.log
# *.out
# __pycache__/
# wandb/

# ---- 脚本并发锁与临时目录(运行产物; 被强杀时可能残留, 不应入 git) ----
.scripts.lock/
.scripts-tmp.*/

.DS_Store

# ---- 一次性会话交接文件(读后即销毁; index.md 仍入 git) ----
handoff/handoff_*.md

# ---- 并行协同工作区表(运行数据; 由 scripts/parallel-workspace.sh 维护, 不入 git) ----
.agentspace-parallel-workspace.txt

scratch/
GIEOF
commit_all "pre-marker .gitignore with user rules"
tag_head
OUT="$(MK="$MARKER" assets replace 2>&1)"
MK="$MARKER" gitign || fail ".gitignore managed region differs from the asset after replace"
[ "$(MK="$MARKER" user_region "$WS/.gitignore")" = "$(printf '%s\n' "# ignore rules below were migrated from the old .gitignore by the plugin update" "*.log" "scratch/")" ] \
  || fail "migrated user region is not exactly the user rules: $(cat "$WS/.gitignore")"
assert_output_contains "$OUT" "gitignore_user_lines: 2"
assert_output_contains "$OUT" "replaced .gitignore"
assert_contains "$WS/.gitignore" "# ignore rules below were migrated from the old .gitignore by the plugin update"

# --- 4b. a user's own comment above their rule migrates with it -------------
# The plugin's own commented-out suggestions are plugin text and are dropped;
# every other comment line is user content and survives next to its rule.
cat > "$WS/.gitignore" <<'GIEOF'
# ---- 实验数据: 全量本地保存, 不入 git ----
iterations/*/data/

# 我自己的实验产物目录
my-artifacts/
# wandb/
# runs/
GIEOF
commit_all "pre-marker .gitignore with a user comment"
tag_head
OUT="$(MK="$MARKER" assets replace 2>&1)"
[ "$(MK="$MARKER" user_region "$WS/.gitignore")" = "$(printf '%s\n' "# ignore rules below were migrated from the old .gitignore by the plugin update" "# 我自己的实验产物目录" "my-artifacts/")" ] \
  || fail "the user comment did not migrate with its rule: $(cat "$WS/.gitignore")"
assert_output_contains "$OUT" "gitignore_user_lines: 1"
# the plugin's own commented suggestions are not carried into the migrated
# user region (they are asset user-region text, not managed text)
[ "$(grep -cF '# wandb/' "$WS/.gitignore" || true)" = "0" ] || fail "the plugin's commented suggestion leaked into the user region"

# --- 5. .gitignore with the marker: user region preserved verbatim ---------
sed '/\.agentspace-version\.json\.tmp\.\*/d' "$ASSET/.gitignore" > "$WS/.gitignore"
printf 'keep-me/\n' >> "$WS/.gitignore"
commit_all "marker .gitignore with a stale managed region"
tag_head
user_before="$(MK="$MARKER" user_region "$WS/.gitignore")"
OUT="$(MK="$MARKER" assets replace 2>&1)"
MK="$MARKER" gitign || fail ".gitignore managed region not refreshed"
[ "$(MK="$MARKER" user_region "$WS/.gitignore")" = "$user_before" ] || fail ".gitignore user region not preserved verbatim"
assert_contains "$WS/.gitignore" "keep-me/"
assert_contains "$WS/.gitignore" ".agentspace-version.json.tmp.*"
assert_output_contains "$OUT" "gitignore_user_lines: 1"
[ "$(grep -c 'ignore rules below were migrated from the old .gitignore by the plugin update' "$WS/.gitignore" || true)" = "0" ] || fail "migration comment added to a marker file"

# --- 6. symlinked managed destination: refused, nothing written ------------
printf '\n# another local edit\n' >> "$WS/templates/note.md"
mv "$WS/scripts/new-plan.sh" "$TMP/new-plan.sh.real"
ln -s "$TMP/new-plan.sh.real" "$WS/scripts/new-plan.sh"
commit_all "symlinked managed destination"
tag_head
edited="$(cat "$WS/templates/note.md")"
SYM_RC=0
SYM="$(assets replace 2>&1)" || SYM_RC=$?
[ "$SYM_RC" -eq 1 ] || fail "replace must refuse a symlinked destination"
assert_output_contains "$SYM" "refusing to write through a symlink"
[ "$(cat "$WS/templates/note.md")" = "$edited" ] || fail "refused replace still wrote a file"
rm -f "$WS/scripts/new-plan.sh"
mv "$TMP/new-plan.sh.real" "$WS/scripts/new-plan.sh"
cp "$ASSET/templates/note.md" "$WS/templates/note.md"
commit_all "restore the managed destination"

# --- 7. no rollback tag at HEAD: writing verbs refuse ---------------------
printf '\n# edit committed away from the tag\n' >> "$WS/templates/note.md"
commit_all "commit without a rollback tag"
TAG_RC=0
TAG_OUT="$(assets replace 2>&1)" || TAG_RC=$?
[ "$TAG_RC" -eq 1 ] || fail "replace must refuse without a rollback tag at HEAD"
assert_output_contains "$TAG_OUT" "no pre-update tag at HEAD"
TAG_RC=0
TAG_OUT="$(assets replace --dry-run 2>&1)" || TAG_RC=$?
[ "$TAG_RC" -eq 0 ] || fail "replace --dry-run must work without a tag: $TAG_OUT"
assert_output_contains "$TAG_OUT" "DRY-RUN replaced templates/note.md"
cp "$ASSET/templates/note.md" "$WS/templates/note.md"
commit_all "restore the template"
tag_head

# --- 8. relocate: move / idempotent re-run / both-exist refusal -----------
printf 'doc\n' > "$WS/notes/tmp-doc.md"
commit_all "relocation source"
tag_head
OUT="$(assets relocate notes/tmp-doc.md notes/moved-doc.md 2>&1)"
assert_output_contains "$OUT" "relocated notes/tmp-doc.md -> notes/moved-doc.md"
assert_output_contains "$OUT" "CHANGED notes/moved-doc.md"
[ ! -e "$WS/notes/tmp-doc.md" ] || fail "relocate left the source behind"
[ -f "$WS/notes/moved-doc.md" ] || fail "relocate did not create the destination"
OUT="$(assets relocate notes/tmp-doc.md notes/moved-doc.md 2>&1)"
assert_output_contains "$OUT" "already notes/moved-doc.md"
printf 'other\n' > "$WS/notes/tmp-doc.md"
expect_rc 1 bash "$UPD/update-assets.sh" "$SB" relocate notes/tmp-doc.md notes/moved-doc.md
rm -f "$WS/notes/tmp-doc.md"
OUT="$(assets relocate notes/nothing-here.md notes/nowhere.md 2>&1)"
assert_output_contains "$OUT" "nothing"

# --- 9. rewrite-path: tracked docs only, plan/base and scripts untouched --
mkdir -p "$WS/utils"
printf 'old/path/doc.md is the canonical location\nand old/path/doc.md again\n' > "$WS/utils/paths.md"
printf 'old/path/doc.md inside a frozen anchor\n' > "$WS/$PLAN_ANCHOR"
printf '\n# old/path/doc.md inside a managed script\n' >> "$WS/scripts/mode.sh"
commit_all "path rewrites"
tag_head
OUT="$(assets rewrite-path old/path/doc.md new/path/doc.md 2>&1)"
assert_output_contains "$OUT" "rewritten utils/paths.md (2)"
assert_contains "$WS/utils/paths.md" "new/path/doc.md"
assert_contains "$WS/$PLAN_ANCHOR" "old/path/doc.md"
assert_contains "$WS/scripts/mode.sh" "old/path/doc.md"
[ "$(tail -c 1 "$WS/utils/paths.md" | od -An -tx1 | tr -d ' ')" = "0a" ] || fail "rewrite-path removed a trailing newline"
cp "$ASSET/scripts/mode.sh" "$WS/scripts/mode.sh"

# --- 9b. untracked files: rewrite-path and the retired census see them -----
printf 'old/path/doc.md referenced from an untracked note\n' > "$WS/notes/newref.md"
# before the rewrite the census names the untracked file; after it the
# retired count is zero (the notes-row doctor noise elsewhere in the verify
# output is expected mid-flow and owned by §9's cleanup)
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --retired old/path/doc.md 2>&1)" || true
assert_output_contains "$VER" "retired_ref: notes/newref.md (1)"
OUT="$(assets rewrite-path old/path/doc.md new/path/doc.md 2>&1)"
assert_output_contains "$OUT" "rewritten notes/newref.md (1)"
assert_contains "$WS/notes/newref.md" "new/path/doc.md"
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --retired old/path/doc.md 2>&1)" || true
assert_output_contains "$VER" "retired_refs: 0"

# --- 9c. a file without a trailing newline keeps its last byte -------------
printf 'token-a at the end, no newline' > "$WS/notes/nonl.md"
OUT="$(assets rewrite-path token-a token-b 2>&1)"
assert_output_contains "$OUT" "rewritten notes/nonl.md (1)"
assert_contains "$WS/notes/nonl.md" "token-b at the end, no newline"
[ "$(tail -c 1 "$WS/notes/nonl.md" | od -An -tx1 | tr -d ' ')" != "0a" ] || fail "rewrite-path added a trailing newline"

# drop the fixtures: doctor owns notes rows and base-plan registration, and the
# verifier must see a workspace the user could legitimately keep
rm -f "$WS/utils/paths.md" "$WS/notes/moved-doc.md" "$WS/$PLAN_ANCHOR" "$WS/notes/newref.md" "$WS/notes/nonl.md"
commit_all "restore the managed script and drop the path fixtures"

# --- 10. prune --dry-run lists a file the newest archive dropped ----------
# A plugin root stub supplies the architecture pair; the real archives never
# declared a file the newest one dropped, so the older snapshot is synthesized.
FAKE="$TMP/fake"
mkdir -p "$FAKE/skills/agentspace-init/assets" "$FAKE/skills/agentspace-update/scripts" \
         "$FAKE/skills/agentspace-update/versions/v$W1" "$FAKE/skills/agentspace-update/versions/v$TARGET"
cp -R "$ASSET" "$FAKE/skills/agentspace-init/assets/agentspace"
cp "$UPD"/update-*.sh "$FAKE/skills/agentspace-update/scripts/"
cp "$VERSIONS/v$TARGET/architecture.json" "$FAKE/skills/agentspace-update/versions/v$TARGET/architecture.json"
python3 - "$VERSIONS/v$TARGET/architecture.json" "$FAKE/skills/agentspace-update/versions/v$W1/architecture.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
d["version"] = sys.argv[2].rsplit("/v", 1)[1].split("/")[0]
d["files"]["scripts/legacy-tool.sh"] = {"type": "script", "managedBy": "plugin"}
open(sys.argv[2], "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
EOF
printf '#!/usr/bin/env bash\necho legacy\n' > "$WS/scripts/legacy-tool.sh"
OUT="$(bash "$FAKE/skills/agentspace-update/scripts/update-assets.sh" "$SB" prune "$W1" --dry-run 2>&1)"
assert_output_contains "$OUT" "DRY-RUN pruned scripts/legacy-tool.sh"
[ -f "$WS/scripts/legacy-tool.sh" ] || fail "prune --dry-run deleted a file"
rm -f "$WS/scripts/legacy-tool.sh"

# --- 10b. replace refuses an asset .gitignore without exactly one marker -----
# The marker is the line the managed region ends at; an asset without it (or
# with two) would have user rules misclassified on the next update. The
# stub's asset copy carries none, then two.
ASSET_GI="$FAKE/skills/agentspace-init/assets/agentspace/.gitignore"
cp "$ASSET_GI" "$TMP/asset.gitignore"
grep -vF -x -- "$MARKER" "$ASSET_GI" > "$TMP/asset.gitignore.edited"
cp "$TMP/asset.gitignore.edited" "$ASSET_GI"
GI_RC=0
GI="$(bash "$FAKE/skills/agentspace-update/scripts/update-assets.sh" "$SB" replace --dry-run 2>&1)" || GI_RC=$?
[ "$GI_RC" -eq 1 ] || fail "replace must refuse an asset .gitignore without the marker"
assert_output_contains "$GI" "region marker exactly once (found 0)"
printf '%s\n%s\n' "$MARKER" "$MARKER" >> "$ASSET_GI"
GI_RC=0
GI="$(bash "$FAKE/skills/agentspace-update/scripts/update-assets.sh" "$SB" replace --dry-run 2>&1)" || GI_RC=$?
[ "$GI_RC" -eq 1 ] || fail "replace must refuse an asset .gitignore with two markers"
assert_output_contains "$GI" "region marker exactly once (found 2)"
cp "$TMP/asset.gitignore" "$ASSET_GI"

# --- 11. expand-light creates only what is missing ------------------------
printf '\n- user note line\n' >> "$WS/notes.md"
rm -f "$WS/env.md" "$WS/register.md" "$WS/handoff/index.md"
rm -rf "$WS/handoff"
commit_all "light workspace gaps"
tag_head
OUT="$(assets expand-light 2>&1)"
assert_output_contains "$OUT" "kept notes.md"
assert_output_contains "$OUT" "kept iterations.md"
assert_output_contains "$OUT" "created env.md"
assert_output_contains "$OUT" "created register.md"
assert_output_contains "$OUT" "created handoff/index.md"
assert_output_not_contains "$OUT" "created exp.md"
# the on-demand modules are not part of the expansion: a full workspace
# starts without them and enables them when needed
assert_output_not_contains "$OUT" "created data"
assert_output_not_contains "$OUT" "created utils"
assert_output_not_contains "$OUT" "created tests"
assert_output_not_contains "$OUT" "created examples"
assert_output_contains "$OUT" "CHANGED env.md"
assert_contains "$WS/notes.md" "user note line"
cmp -s "$WS/env.md" "$ASSET/env.md" || fail "expand-light did not copy env.md from the assets"
[ ! -e "$WS/exp" ] && [ ! -e "$WS/exp.md" ] || fail "expand-light created removed exp files"
[ -f "$WS/notes/.gitkeep" ] || fail "expand-light did not create notes/.gitkeep"

# --- 11b. rollback: the ledger returns to the tagged pre-update state --------
# An update in flight: replace changed a tracked script and an untracked file
# was created. Ignored local data must survive the rollback.
commit_all "commit the expanded workspace"
printf '\n# older workspace edit\n' >> "$WS/scripts/mode.sh"
commit_all "older workspace script"
tag_head
assets replace >/dev/null 2>&1
printf 'created by the update\n' > "$WS/notes/update-created.md"
mkdir -p "$WS/data"
printf 'local data\n' > "$WS/data/rollback-kept.txt"
[ -n "$(git -C "$WS" status --porcelain)" ] || fail "fixture broken: the in-flight update left a clean tree"
n_untracked="$(git -C "$WS" clean -nd 2>/dev/null | grep -c . || true)"
[ "$n_untracked" -gt 0 ] || fail "fixture broken: no untracked file for rollback to remove"
# an untracked nested git repository: git clean will not remove it, so the
# rollback must refuse in the dry-run and the real run, naming the path
mkdir -p "$WS/notes/nested-repo"
git -C "$WS/notes/nested-repo" init -q
printf 'nested content\n' > "$WS/notes/nested-repo/content.md"
git -C "$WS/notes/nested-repo" -c user.name=test -c user.email=test@test add -A >/dev/null
git -C "$WS/notes/nested-repo" -c user.name=test -c user.email=test@test commit -qm nested >/dev/null
head_before_nested="$(git -C "$WS" rev-parse HEAD)"
NR_RC=0
NR_OUT="$(assets rollback "$TAG" --dry-run 2>&1)" || NR_RC=$?
[ "$NR_RC" -eq 1 ] || fail "rollback --dry-run must refuse an untracked nested repo: $NR_OUT"
assert_output_contains "$NR_OUT" "untracked nested git repository"
assert_output_contains "$NR_OUT" "notes/nested-repo"
NR_RC=0
NR_OUT="$(assets rollback "$TAG" 2>&1)" || NR_RC=$?
[ "$NR_RC" -eq 1 ] || fail "rollback must refuse an untracked nested repo: $NR_OUT"
assert_output_contains "$NR_OUT" "untracked nested git repository"
[ "$head_before_nested" = "$(git -C "$WS" rev-parse HEAD)" ] || fail "the refused rollback moved HEAD"
[ -f "$WS/notes/nested-repo/content.md" ] || fail "the refused rollback removed the nested repo"
rm -rf "$WS/notes/nested-repo"
before="$(git -C "$WS" status --porcelain)"
OUT="$(assets rollback "$TAG" --dry-run 2>&1)"
assert_output_contains "$OUT" "DRY-RUN reset --hard $TAG"
assert_output_contains "$OUT" "DRY-RUN remove notes/update-created.md"
# the paths the reset and the clean will touch are listed before the mutation
assert_output_contains "$OUT" "rollback_discard: scripts/mode.sh"
assert_output_contains "$OUT" "rollback_discard: notes/update-created.md"
[ "$before" = "$(git -C "$WS" status --porcelain)" ] || fail "rollback --dry-run changed the tree"
OUT="$(assets rollback "$TAG" 2>&1)"
assert_output_contains "$OUT" "rolled_back: $TAG"
assert_output_contains "$OUT" "removed_untracked: $n_untracked"
assert_output_contains "$OUT" "rollback_discard: scripts/mode.sh"
assert_output_contains "$OUT" "rollback_discard: notes/update-created.md"
assert_output_not_contains "$OUT" "CHANGED"
[ -z "$(git -C "$WS" status --porcelain)" ] || fail "rollback left the tree dirty"
git -C "$WS" diff --quiet "$TAG" -- . || fail "the tree differs from the tag after rollback"
cmp -s "$WS/scripts/mode.sh" "$ASSET/scripts/mode.sh" && fail "rollback did not restore the tagged (older) script"
[ ! -e "$WS/notes/update-created.md" ] || fail "rollback kept a file the update created"
[ -f "$WS/data/rollback-kept.txt" ] || fail "rollback removed ignored local data"
OUT="$(assets rollback "$TAG" 2>&1)"
assert_output_contains "$OUT" "removed_untracked: 0"
# once the update is committed HEAD is past the tag: history is undone with revert
printf '\ncommitted after the tag\n' >> "$WS/env.md"
commit_all "commit after the tag"
head_before="$(git -C "$WS" rev-parse HEAD)"
RB_RC=0
RB="$(assets rollback "$TAG" 2>&1)" || RB_RC=$?
[ "$RB_RC" -eq 1 ] || fail "rollback must refuse once HEAD moved past the tag"
assert_output_contains "$RB" "HEAD has moved past $TAG; undo the update commit with git revert instead"
[ "$head_before" = "$(git -C "$WS" rev-parse HEAD)" ] || fail "the refused rollback still moved HEAD"
git -C "$WS" reset -q --hard "$TAG^{commit}"
rm -f "$WS/data/rollback-kept.txt"

# --- 12. verify: PASS right after replace (doctor [0] is expected) --------
printf '\n# local edit before the final replace\n' >> "$WS/scripts/status.sh"
commit_all "commit a stale managed script"
tag_head
OUT="$(assets replace 2>&1)"
assert_output_contains "$OUT" "replaced scripts/status.sh"
[ -n "$(git -C "$WS" status --porcelain)" ] || fail "replace left nothing to commit (fixture broken)"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS after replace: $VER"
assert_output_contains "$VER" "VERIFY: PASS"
assert_output_contains "$VER" "managed_mismatch: 0"

# --- 13. verify: a user-owned AGENTS.md section was altered --------------
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## Project Overview")
j = s.index("\n", i) + 1
open(p, "w", encoding="utf-8").write(s[:j] + "本项目简介被改动了\n" + s[j:])
EOF
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL when a user-owned AGENTS.md section changed"
assert_output_contains "$VER" "user-owned AGENTS.md section changed: ## Project Overview"
assert_output_contains "$VER" "VERIFY: FAIL"
gc checkout "$TAG" -- AGENTS.md

# --- 14. verify: drift in a managed AGENTS.md area is reported, never fatal
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## Discipline")
j = s.index("\n", i) + 1
open(p, "w", encoding="utf-8").write(s[:j] + "- 本地补充的一条纪律\n" + s[j:])
EOF
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "managed-area drift must stay informational: $VER"
assert_output_contains "$VER" "managed_drift: - 本地补充的一条纪律"
gc checkout "$TAG" -- AGENTS.md

# --- 14b. verify: a custom "## " section is workspace-owned too -------------
# The pre-update file carries a custom section next to the three user-owned
# ones. Its body must survive byte-identically; its heading may be renamed.
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## User Rules")
open(p, "w", encoding="utf-8").write(s[:i] + "## 团队约定\n\n- 代码评审必须两人。\n\n" + s[i:])
EOF
commit_all "workspace with a custom section"
tag_head
verify() { VER_RC=0; VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" "$@" 2>&1)" || VER_RC=$?; }

# altered body → FAIL, naming the section, and not filed as managed drift
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s.replace("- 代码评审必须两人。", "- 代码评审必须三人。", 1))
EOF
verify
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL when a custom section changed: $VER"
assert_output_contains "$VER" "user-owned AGENTS.md section changed: ## 团队约定"
assert_output_not_contains "$VER" "managed_drift: - 代码评审必须三人。"
gc checkout "$TAG" -- AGENTS.md

# removed section → FAIL
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
i = s.index("## 团队约定")
j = s.index("## User Rules")
open(p, "w", encoding="utf-8").write(s[:i] + s[j:])
EOF
verify
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL when a custom section is gone: $VER"
assert_output_contains "$VER" "user-owned AGENTS.md section missing: ## 团队约定"
gc checkout "$TAG" -- AGENTS.md

# a renamed user heading with an identical body pairs by key → PASS (either
# spelling: the asset is English now, the pre-English heading still pairs)
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
assert s.count("## Project Overview\n") == 1, "fixture anchor missing"
open(p, "w", encoding="utf-8").write(s.replace("## Project Overview\n", "## 项目简介\n", 1))
EOF
verify
[ "$VER_RC" -eq 0 ] || fail "a renamed user heading with an identical body must PASS: $VER"
assert_output_contains "$VER" "agents_md_heading_renamed: ## Project Overview -> ## 项目简介"
assert_output_contains "$VER" "agents_md_user_sections: match"
assert_output_contains "$VER" "agents_md_sections_preserved: 1"
assert_output_contains "$VER" "VERIFY: PASS"
gc checkout "$TAG" -- AGENTS.md

# a section only the working tree has is information, never a failure
printf '\n## 发布清单\n\n- 发布前跑 verify-release。\n' >> "$WS/AGENTS.md"
verify
[ "$VER_RC" -eq 0 ] || fail "a new custom section must not fail the verification: $VER"
assert_output_contains "$VER" "agents_md_new_section: ## 发布清单"
assert_output_contains "$VER" "VERIFY: PASS"
gc checkout "$TAG" -- AGENTS.md

# --- 15. verify: a newly broken link ------------------------------------
printf '[missing](missing-file.md)\n' > "$WS/notes/broken-link.md"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL on a newly broken link"
assert_output_contains "$VER" "new_broken_link: notes/broken-link.md -> missing-file.md"
rm -f "$WS/notes/broken-link.md"

# --- 15b. links that leave the ledger are judged on the filesystem ---------
# A target outside the ledger (relative, resolving above the root, or
# absolute) is never part of the tag tree: an existing one is not a broken
# link in either mode, a missing one is in both. The project-root file exists
# only outside the ledger, so folding ".." away would misreport it.
printf 'x\n' > "$TMP/outside-ledger.txt"
printf 'x\n' > "$SB/outside-target.txt"
printf '[project root](../../outside-target.txt)\n[host ignore](../../.gitignore)\n[absolute](%s)\n[missing outward](../../not-there.md)\n[missing inward](not-there-either.md)\n' \
  "$TMP/outside-ledger.txt" > "$WS/notes/outward.md"
commit_all "outward links"
tag_head
broken_links() { ( UL_PROJECT_ROOT="$SB"; . "$UPD/update-lib.sh"; ul_broken_links "$@" ); }
for mode in "worktree" "tree $TAG"; do
  # shellcheck disable=SC2086
  OUT="$(broken_links $mode)"
  assert_output_contains "$OUT" "$(printf 'notes/outward.md\t../../not-there.md')"
  assert_output_contains "$OUT" "$(printf 'notes/outward.md\tnot-there-either.md')"
  assert_output_not_contains "$OUT" "outside-target.txt"
  assert_output_not_contains "$OUT" "../../.gitignore"
  assert_output_not_contains "$OUT" "$TMP/outside-ledger.txt"
done
verify
assert_output_not_contains "$VER" "new_broken_link: notes/outward.md"
rm -f "$WS/notes/outward.md" "$TMP/outside-ledger.txt" "$SB/outside-target.txt"
commit_all "drop the outward-link fixture"
tag_head

# --- 15c. targets the naive parser misreported: percent-encoding, angle
#          brackets, balanced parentheses, fenced examples, definitions,
#          links inside HTML comments (registration examples, retired rows) --
# (fixtures live under utils/ — doctor owns notes/ rows, and this case needs a
# fully green verifier)
# utils/ is an on-demand module now: enable it for the link fixtures
bash "$WS/scripts/optional-module.sh" enable utils >/dev/null
printf 'x\n' > "$WS/utils/my file.md"
mkdir -p "$WS/utils/dir(1)"
printf 'x\n' > "$WS/utils/dir(1)/page.md"
cat > "$WS/utils/weird-links.md" <<'EOF'
[a](my%20file.md)
[b](<my file.md>)
[c](dir(1)/page.md)

```
[f](missing-fenced.md)
```

<!-- 登记示例: [retired](missing-commented.md)
     continued on the next line: [retired too](missing-commented-2.md) -->
[g](my%20file.md)

[def]: my%20file.md
EOF
commit_all "weird but healthy link targets"
tag_head
verify
[ "$VER_RC" -eq 0 ] || fail "healthy odd link targets must not fail the verifier: $VER"
assert_output_not_contains "$VER" "new_broken_link: "
BL_OUT="$(broken_links worktree)"
assert_output_not_contains "$BL_OUT" "my%20file.md"
assert_output_not_contains "$BL_OUT" "missing-fenced.md"
assert_output_not_contains "$BL_OUT" "missing-commented.md"
assert_output_not_contains "$BL_OUT" "missing-commented-2.md"

# a percent-encoded target whose decoded path exists only in the tag tree is
# broken in worktree mode and healthy in tree mode — under the written spelling
printf 'x\n' > "$WS/utils/enc-file.md"
printf '[e](enc%%2Dfile.md)\n' > "$WS/utils/enclink.md"
commit_all "encoded target fixtures"
tag_head
rm "$WS/utils/enc-file.md"
BL_OUT="$(broken_links worktree)"
assert_output_contains "$BL_OUT" "$(printf 'utils/enclink.md\tenc%%2Dfile.md')"
BL_OUT="$(broken_links tree "$TAG")"
assert_output_not_contains "$BL_OUT" "enclink.md"
printf 'x\n' > "$WS/utils/enc-file.md"

# both spellings missing: reported once, under the spelling as written
printf '[d](gone%%20file.md)\n[2]: missing-target.md\n' > "$WS/utils/broken-weird.md"
verify
[ "$VER_RC" -eq 1 ] || fail "a broken percent-encoded target must fail the verifier: $VER"
assert_output_contains "$VER" "new_broken_link: utils/broken-weird.md -> gone%20file.md"
assert_output_contains "$VER" "new_broken_link: utils/broken-weird.md -> missing-target.md"
[ "$(printf '%s\n' "$VER" | grep -cF 'gone%20file.md')" = "1" ] || fail "the encoded target was reported more than once"
rm -f "$WS/utils/broken-weird.md"
rm -f "$WS/utils/weird-links.md" "$WS/utils/enclink.md" "$WS/utils/enc-file.md" "$WS/utils/my file.md"
rm -rf "$WS/utils/dir(1)"
commit_all "drop the weird-link fixtures"
tag_head

# --- 15b. verify: moved files keep pre-existing broken-link identity, not new ones ---
printf '[old](missing-old.md)\n' > "$WS/utils/moved-doc.md"
commit_all "moved link fixture"
tag_head
mkdir -p "$WS/utils/sub"
git -C "$WS" mv utils/moved-doc.md utils/sub/moved-doc.md >/dev/null
commit_all "move doc with pre-existing broken link"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "pure file move must not turn a pre-existing broken link into a new one: $VER"
assert_output_contains "$VER" "new_broken_links: 0"
printf '[new](brand-new-missing.md)\n' >> "$WS/utils/sub/moved-doc.md"
commit_all "add new broken link to moved doc"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "new broken link in moved file must fail: $VER"
assert_output_contains "$VER" "new_broken_link: utils/sub/moved-doc.md -> brand-new-missing.md"
assert_output_not_contains "$VER" "new_broken_link: utils/sub/moved-doc.md -> missing-old.md"
rm -rf "$WS/utils/sub"
commit_all "drop moved link fixture"
tag_head

# --- 16. verify: retired tokens fail outside plan/base, never inside -----
printf 'legacy-token still referenced here\n' > "$WS/utils/legacy.md"
commit_all "retired token fixture"
tag_head
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --retired legacy-token 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL on a retired token outside plan/base/"
assert_output_contains "$VER" "retired_ref: utils/legacy.md (1)"
rm -f "$WS/utils/legacy.md"
commit_all "drop the retired token fixture"
tag_head
make_plan_ready "$WS" "immutable contract" dev
IMMUTABLE_CONTRACT="${READY_PLAN_PKG#$WS/}/plan.md"
printf 'legacy-token lives in a frozen contract\n' >> "$WS/$IMMUTABLE_CONTRACT"
commit_all "plan contract carrying the retired token"
tag_head
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" --retired legacy-token 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "a retired token in a plan contract must not fail: $VER"
assert_output_contains "$VER" "retired_ref_immutable: $IMMUTABLE_CONTRACT (1)"
assert_output_contains "$VER" "VERIFY: PASS"

# --- 17. verify: a managed file altered after replace -------------------
printf '\n# post-update drift\n' >> "$WS/scripts/lib.sh"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL when a managed file drifts"
assert_output_contains "$VER" "scripts/lib.sh is not byte-identical to the asset"
assets replace >/dev/null 2>&1
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS again after replace: $VER"

# --- 18. verify: wrong recorded version --------------------------------
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$SB" "$W1" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL on a wrong recorded version"
assert_output_contains "$VER" "recorded version is '$W1'"

# --- 19. update-version.sh: explicit root, marker stays current --------
OUT="$(cd "$WS/plan" && bash "$UPD/update-version.sh" "$SB" "$TARGET" 2>&1)"
assert_output_contains "$OUT" "Workspace:"
assert_contains "$WS/.agentspace-version.json" "\"version\": \"$TARGET\""

# --- 19b. --synced in both directions; shipped-link subtraction; edition ----
# A stub plugin root carries the fixture pair: the baseline (a byte copy of
# this release's AGENTS.md asset) and its next-release asset, which adds one
# managed line and one managed HTML comment line to Discipline.
FAKE3="$TMP/fake-r3"
mkdir -p "$FAKE3/skills/agentspace-init/assets" "$FAKE3/skills/agentspace-update/scripts" \
         "$FAKE3/skills/agentspace-update/versions/v$TARGET"
cp -R "$ASSET" "$FAKE3/skills/agentspace-init/assets/agentspace"
cp "$UPD"/update-*.sh "$FAKE3/skills/agentspace-update/scripts/"
cp "$VERSIONS/v$TARGET/architecture.json" "$FAKE3/skills/agentspace-update/versions/v$TARGET/architecture.json"
FAKE3_ASSETS="$FAKE3/skills/agentspace-init/assets/agentspace"
cp "$ASSET/AGENTS.md" "$TMP/baseline-r3.md"
python3 - "$FAKE3_ASSETS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = "## Discipline\n\n"
assert s.count(old) == 1, "fixture anchor missing"
s = s.replace(old, old + "- [MUST] 资产新增的托管行\n<!-- 资产新增的托管注释 -->\n", 1)
open(p, "w", encoding="utf-8").write(s)
EOF
verify_r3() {  # <scripts-dir> [extra args...]
  local root="$1"
  shift
  VER_RC=0
  VER="$(bash "$root/update-verify.sh" "$SB" "$TARGET" "$TAG" "$@" 2>&1)" || VER_RC=$?
}

# (a) the workspace is still at the baseline text: the asset's added managed
#     line is missing, its added comment line never is — every list is
#     comment-stripped the same way
cp "$TMP/baseline-r3.md" "$WS/AGENTS.md"
commit_all "workspace still at the baseline (sync never ran)"
tag_head
verify_r3 "$FAKE3/skills/agentspace-update/scripts" --synced "$TMP/baseline-r3.md"
[ "$VER_RC" -eq 1 ] || fail "verify must catch a skipped sync on an additions-only release: $VER"
assert_output_contains "$VER" "asset managed line is not in the workspace (sync skipped or incomplete): - [MUST] 资产新增的托管行"
assert_output_not_contains "$VER" "资产新增的托管注释"
assert_output_contains "$VER" "sync_missing_refs: 1"
assert_output_contains "$VER" "sync_dropped_refs: 0"
assert_output_contains "$VER" "VERIFY: FAIL"

# (b) after the real sync the same command passes: zero missing, and the
#     comment line the asset ships is installed but never reported
SY="$(bash "$FAKE3/skills/agentspace-update/scripts/update-assets.sh" "$SB" sync-agents-md --baseline "$TMP/baseline-r3.md" 2>&1)" \
  || fail "the fixture sync failed: $SY"
assert_contains "$WS/AGENTS.md" "<!-- 资产新增的托管注释 -->"
verify_r3 "$FAKE3/skills/agentspace-update/scripts" --synced "$TMP/baseline-r3.md"
[ "$VER_RC" -eq 0 ] || fail "verify must PASS after the sync ran: $VER"
assert_output_contains "$VER" "sync_missing_refs: 0"
assert_output_contains "$VER" "sync_dropped_refs: 0"
assert_output_contains "$VER" "VERIFY: PASS"

# (c) a customized mode value is state: the sync check stays silent
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
i = lines.index("## agentspace mode")
assert lines[i + 1] == "hybrid", "fixture anchor missing"
lines[i + 1] = "standalone"
open(p, "w", encoding="utf-8").write("\n".join(lines))
EOF
verify_r3 "$FAKE3/skills/agentspace-update/scripts" --synced "$TMP/baseline-r3.md"
[ "$VER_RC" -eq 0 ] || fail "a customized mode value must not fail the sync check: $VER"
assert_output_contains "$VER" "sync_missing_refs: 0"

# (d) a shipped broken link in AGENTS.md — a file that existed at the tag —
#     is reported, never subtracted
python3 - "$WS/AGENTS.md" "$FAKE3_ASSETS/AGENTS.md" <<'EOF'
import sys
for p in sys.argv[1:3]:
    s = open(p, encoding="utf-8").read()
    old = "## Discipline\n\n"
    assert old in s, "fixture anchor missing"
    s = s.replace(old, old + "[x](no-such-file.md)\n", 1)
    open(p, "w", encoding="utf-8").write(s)
EOF
verify_r3 "$FAKE3/skills/agentspace-update/scripts" --synced "$TMP/baseline-r3.md"
[ "$VER_RC" -eq 1 ] || fail "verify must report a broken link the release introduced into AGENTS.md: $VER"
assert_output_contains "$VER" "new_broken_link: AGENTS.md -> no-such-file.md"

# ... while the day-one link of a file the update installed (absent at the
# tag — the expansion shape) stays subtracted
gc checkout "$TAG" -- AGENTS.md
rm -f "$WS/iterations.md"
commit_all "a tree without iterations.md (the update will install it)"
tag_head
OUT="$(assets expand-light 2>&1)"
assert_output_contains "$OUT" "created iterations.md"
verify_r3 "$UPD" --synced "$TMP/baseline-r3.md"
assert_output_not_contains "$VER" "new_broken_link: iterations.md"

# (e) the edition check is two-directional: a light block on a workspace that
#     was full at the tag fails on its own message
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
j = s.index("## Project Overview")
open(p, "w", encoding="utf-8").write(s[:j] + "## agentspace edition\n\nlight\n\n" + s[j:])
EOF
verify_r3 "$UPD"
[ "$VER_RC" -eq 1 ] || fail "verify must fail on a light edition block after a full-shape update: $VER"
assert_output_contains "$VER" "AGENTS.md carries a light edition block after an update that did not start from a light workspace — the file was not brought to the full shape"
assert_output_not_contains "$VER" "still carries its light edition block"
gc checkout "$TAG" -- AGENTS.md

# --- 20. rollback on a ledger without .gitignore keeps its own lock --------
# A light workspace ships no .gitignore: the lock and the temp directory the
# verb holds are untracked there. git clean must leave them alone — the count
# equals what a plain preview lists before the verb runs (no lock exists yet).
SB2="$(build_sandbox t43-lock)" || fail "cannot build the second sandbox"
WS2="$SB2/AGENTSPACE"
gc2() { git -C "$WS2" -c user.name=test -c user.email=test@test "$@"; }
gc2 rm -q --cached .gitignore
rm -f "$WS2/.gitignore"
gc2 commit -qm "ledger without .gitignore" >/dev/null
gc2 tag "$TAG"
printf '\n# in-flight edit\n' >> "$WS2/notes.md"
printf 'created by the update\n' > "$WS2/notes/update-created.md"
n_expected="$(git -C "$WS2" clean -nd 2>/dev/null | grep -c . || true)"
[ "$n_expected" -gt 0 ] || fail "fixture broken: nothing untracked in the second ledger"
OUT="$(bash "$UPD/update-assets.sh" "$SB2" rollback "$TAG" 2>&1)"
assert_output_contains "$OUT" "rolled_back: $TAG"
assert_output_contains "$OUT" "removed_untracked: $n_expected"
[ -z "$(git -C "$WS2" status --porcelain)" ] || fail "rollback left the second ledger dirty"
if ls -A "$WS2" | grep -q '^\.scripts-\(lock\|tmp\)'; then fail "rollback left its lock or temp directory behind"; fi
rm -rf "$SB2"

rm -rf "$SB" "$TMP"
echo "PASS t43"
