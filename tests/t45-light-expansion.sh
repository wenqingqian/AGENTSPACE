#!/usr/bin/env bash
# t45: light → full expansion through the update scripts — the pieces that
# make a light workspace a full one, at the current version (no changelog
# chain to lean on):
#   - preflight reports the edition, and a light workspace at the current
#     version is ALREADY-CURRENT with the expansion named as available
#   - the expansion sync (update-assets.sh expand-light + sync-agents-md with
#     the workspace version's archived light asset) brings AGENTS.md to the
#     full shape; user-owned bodies, a custom section, the preamble and lines
#     added to managed sections all come through
#   - the verifier refuses a workspace that was light and still carries its
#     light edition block: module files expanded, AGENTS.md left behind
set -euo pipefail
. "$(dirname "$0")/lib.sh"

LIGHT_INIT="$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh"
UPD="$REPO/skills/agentspace-update/scripts"
SB="$(mktemp -d /tmp/as-test-t45-XXXXXX)" || fail "mktemp"
PROJ="$SB/project"
WS="$PROJ/AGENTSPACE"
MARKER="<!-- workspace additions kept by the update -->"

mkdir -p "$PROJ"
OUT="$(cd "$PROJ" && bash "$LIGHT_INIT" 2>&1)" || fail "init-light failed: $OUT"
TARGET="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['version'])" "$WS/.agentspace-version.json")"
[ -n "$TARGET" ] || fail "cannot read the workspace version"
SNAP="$REPO/skills/agentspace-update/versions/v$TARGET/agents-md-light.md"
[ -f "$SNAP" ] || fail "versions/v$TARGET/agents-md-light.md missing — every archive ships its light asset"
cmp -s "$SNAP" "$REPO/skills/agentspace-init-light/assets/agentspace/AGENTS.md" \
  || fail "versions/v$TARGET/agents-md-light.md differs from the light asset"

gc() { git -C "$WS" -c user.name=test -c user.email=test@test "$@"; }
commit_all() { gc add -A >/dev/null && gc commit -qm "$1" >/dev/null; }

# --- 1. preflight: current version, light edition, expansion available -------
PRE_RC=0
PRE="$(bash "$UPD/update-preflight.sh" "$PROJ" "$TARGET" 2>&1)" || PRE_RC=$?
[ "$PRE_RC" -eq 0 ] || fail "preflight of a current light workspace must exit 0, got $PRE_RC: $PRE"
assert_output_contains "$PRE" "edition: light"
assert_output_contains "$PRE" "PREFLIGHT: ALREADY-CURRENT (consistent)"
assert_output_contains "$PRE" "light workspace at v$TARGET"

# --- 2. marker lines: the workspace a real project has after some use ---------
python3 - "$WS/AGENTS.md" <<'EOF'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
heads = [i for i, l in enumerate(lines) if l.startswith("## ")]
ins = {}
for n, h in enumerate(heads):
    title = lines[h]
    if title in ("## agentspace mode", "## agentspace edition"):
        continue
    end = heads[n + 1] if n + 1 < len(heads) else len(lines)
    j = end
    while j > h and lines[j - 1].strip() == "":
        j -= 1
    ins.setdefault(j, []).append("- MARK-" + title[3:].replace(" ", "-"))
ins.setdefault(1, []).append("> MARK-preamble")
out = []
for i, line in enumerate(lines):
    if i == heads[-1]:
        out += ["## Marker Custom Section", "", "- MARK-custom", ""]
    out.append(line)
    out += ins.get(i, [])
open(p, "w", encoding="utf-8").write("\n".join(out))
EOF
N_MARK="$(grep -c 'MARK-' "$WS/AGENTS.md")"
[ "$N_MARK" -ge 8 ] || fail "fixture broken: $N_MARK marker lines"
commit_all "lived-in light workspace"
TAG="pre-update-v$TARGET"
gc tag "$TAG" >/dev/null
git -C "$WS" show "$TAG:AGENTS.md" > "$SB/AGENTS.before.md"

# --- 2b. a user .gitignore rule ignores notes/ (the light workspace gains the
#         full asset's .gitignore with the rule in its user region) ----------
cp "$REPO/skills/agentspace-init/assets/agentspace/.gitignore" "$WS/.gitignore"
printf 'notes/\n' >> "$WS/.gitignore"

# --- 3. the edition check: expanded files without the sync FAIL ----------------
bash "$UPD/update-assets.sh" "$PROJ" expand-light --dry-run >/dev/null || fail "expand-light --dry-run failed"
EX="$(bash "$UPD/update-assets.sh" "$PROJ" expand-light 2>&1)" || fail "expand-light failed: $EX"
assert_output_contains "$EX" "created iterations.md"
# complete: every file a full init ships exists afterwards (the iterations
# index once went missing here — new-iteration.sh then had no index to write)
while IFS= read -r f; do
  [ -f "$WS/$f" ] || fail "expand-light did not create $f"
done < <(cd "$REPO/skills/agentspace-init/assets/agentspace" && find . -type f | sed 's|^./||')
for d in iterations exp/todo exp/doing exp/done data examples utils tests notes handoff; do
  [ -d "$WS/$d" ] || fail "expand-light did not create $d/"
done
# the user's notes/ rule: the directory is created on disk but never joins the
# commit manifest — one ignored path would make git add refuse the whole list
if printf '%s\n' "$EX" | grep -Eq '^CHANGED notes($| |/)'; then
  fail "expand-light put the gitignored notes/ directory into the manifest"
fi
assert_output_contains "$EX" "ignored notes/.gitkeep"
R5_PATHS=""
while IFS= read -r l; do
  if [ "${l#CHANGED }" != "$l" ]; then R5_PATHS="$R5_PATHS ${l#CHANGED }"; fi
done <<EOF
$EX
EOF
git -C "$WS" add -- $R5_PATHS || fail "git add refused the expand-light manifest: $R5_PATHS"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$PROJ" "$TARGET" "$TAG" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 1 ] || fail "verify must FAIL while a light workspace still carries its edition block: $VER"
assert_output_contains "$VER" "still carries its light edition block"
assert_output_contains "$VER" "agents_md_edition: light"

# --- 4. the expansion sync ------------------------------------------------------
SY="$(bash "$UPD/update-assets.sh" "$PROJ" sync-agents-md --baseline "$SNAP" 2>&1)" || fail "expansion sync failed: $SY"
assert_output_contains "$SY" "CHANGED AGENTS.md"
assert_not_contains "$WS/AGENTS.md" "## agentspace edition"
[ "$(grep -c 'MARK-' "$WS/AGENTS.md")" = "$N_MARK" ] || fail "marker lines lost: $(grep -c 'MARK-' "$WS/AGENTS.md") of $N_MARK"
assert_contains "$WS/AGENTS.md" "### exp — experiment records"
assert_contains "$WS/AGENTS.md" "## Marker Custom Section"
python3 - "$SB/AGENTS.before.md" "$WS/AGENTS.md" "$MARKER" <<'EOF' || fail "marker lines did not land where the workspace wrote them"
import sys
before, after, marker = sys.argv[1], sys.argv[2], sys.argv[3]
def sections(path):
    lines = open(path, encoding="utf-8").read().split("\n")
    heads = [i for i, l in enumerate(lines) if l.startswith("## ")]
    out = {}
    for n, h in enumerate(heads):
        end = heads[n + 1] if n + 1 < len(heads) else len(lines)
        out.setdefault(lines[h], lines[h + 1:end])
    return lines[:heads[0]], out
pre_b, sb = sections(before)
pre_a, sa = sections(after)
problems = []
text = lambda ls: [l for l in ls if l.strip()]
user = ("## Project Overview", "## Host Repositories", "## User Rules")
for h in user:
    # the workspace's own lines come through; the plugin's placeholder inside
    # the section gives way to them
    if [l for l in sb[h] if "MARK-" in l] != [l for l in sa[h] if "MARK-" in l]:
        problems.append("user-owned section lost or changed its own lines: " + h)
    if any(l.lstrip().startswith("<!--") for l in sa[h]):
        problems.append("the plugin's placeholder stayed beside workspace content in " + h)
if not any(l.startswith("> Maintained by the user") for l in sa["## User Rules"]):
    problems.append("the User Rules guidance is not the asset's")
custom = "## Marker Custom Section"
if text(sb[custom]) != text(sa[custom]):
    problems.append("the custom section changed")
if problems:
    print("\n".join(problems)); sys.exit(1)
EOF
# idempotent: a second run changes nothing
SY2="$(bash "$UPD/update-assets.sh" "$PROJ" sync-agents-md --baseline "$SNAP" 2>&1)" || fail "second sync failed: $SY2"
assert_output_contains "$SY2" "same AGENTS.md"

# --- 5. markers + verification: PASS with the expansion baseline in --synced --
# step 6.5 of the update flow: markers and the full architecture snapshot (the
# light one lists the plan module only)
bash "$UPD/update-version.sh" "$PROJ" "$TARGET" >/dev/null || fail "update-version.sh failed"
cp "$REPO/skills/agentspace-update/versions/v$TARGET/architecture.json" "$WS/.agentspace-architecture.json"
VER_RC=0
VER="$(bash "$UPD/update-verify.sh" "$PROJ" "$TARGET" "$TAG" --synced "$SNAP" 2>&1)" || VER_RC=$?
[ "$VER_RC" -eq 0 ] || fail "verify must PASS after the expansion sync: $VER"
assert_output_contains "$VER" "agents_md_edition: full"
assert_output_contains "$VER" "sync_dropped_refs: 0"
assert_output_contains "$VER" "VERIFY: PASS"
assert_output_not_contains "$VER" "new_broken_link: "

# --- 6. the update commit: the expanded workspace is a healthy full one -------
commit_all "update: light -> full at v$TARGET"
DR="$(bash "$WS/scripts/doctor.sh" 2>/dev/null | tail -1 || true)"
[ "$DR" = "Workspace consistent ✓" ] || fail "doctor after the expansion: $DR"
ST="$(bash "$WS/scripts/status.sh" 2>/dev/null || true)"
assert_output_contains "$ST" "# AGENTSPACE Status"

rm -rf "$SB"
echo "PASS t45"
