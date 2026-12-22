#!/usr/bin/env bash
set -euo pipefail

# update-verify.sh — read-only convergence check after an update.
# Usage: update-verify.sh <PROJECT_ROOT> <RECORDED_VERSION> <TAG> [--current] [--retired <token>...] [--synced <baseline>...]
#
# Prints key: value lines, then VERIFY: PASS (exit 0) or VERIFY: FAIL (exit 1).
# <TAG> is the pre-update rollback tag: it supplies the state to compare against
# for the workspace-owned AGENTS.md sections and for the broken-link set.
# --current is the post-update audit mode: it still checks managed files,
# architecture, links, sync and retired tokens, but skips the user-owned
# AGENTS.md section invariant (a later session may legitimately correct its own
# prose under the discovery-correction rule). It reports current and
# pre-existing broken-link counts in addition to new links.
# --retired tokens are path/id tokens the update was supposed to eliminate
# outside immutable plan package contracts. --synced names the baselines the
# AGENTS.md sync ran with (repeatable: every --baseline file of the changelog's
# sync line, and the light-expansion sync's): with one, the workspace's
# managed text and the asset's must name each other — every managed line the
# asset dropped must be gone from the workspace, and every managed line the
# asset adds must be present in it, so a skipped sync fails in either
# direction. A workspace that was light at <TAG> must no longer carry its
# light edition block — and no workspace may carry one after an update.
#
# Nothing under the workspace is written.

usage() {
  printf 'Usage: update-verify.sh <PROJECT_ROOT> <RECORDED_VERSION> <TAG> [--current] [--retired <token>...] [--synced <baseline>...]\n' >&2
  exit 3
}

[ "$#" -ge 3 ] || usage
UL_PROJECT_ROOT="$1"
RECORDED="$2"
TAG="$3"
shift 3
RETIRED=()
SYNCED=()
CURRENT=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --current)
      CURRENT=1; shift
      ;;
    --retired)
      shift
      _n=0
      while [ "$#" -gt 0 ]; do
        case "$1" in --*) break ;; esac
        RETIRED+=("$1"); shift; _n=$((_n + 1))
      done
      [ "$_n" -gt 0 ] || usage
      ;;
    --synced)
      shift
      _n=0
      while [ "$#" -gt 0 ]; do
        case "$1" in --*) break ;; esac
        SYNCED+=("$1"); shift; _n=$((_n + 1))
      done
      [ "$_n" -gt 0 ] || usage
      ;;
    *) usage ;;
  esac
done

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/update-lib.sh"

ul_ver_valid "$RECORDED" || usage

ul_kv workspace "$WS"
ul_kv recorded_version "$RECORDED"
ul_kv tag "$TAG"
ul_kv verify_mode "$( [ "$CURRENT" -eq 1 ] && printf current || printf update )"

if [ ! -d "$WS" ] || [ ! -d "$WS/scripts" ]; then
  printf 'error: not an AGENTSPACE workspace: %s (no scripts/)\n' "$WS" >&2
  exit 1
fi
if ! git -C "$WS" rev-parse --verify --quiet "$TAG^{commit}" >/dev/null 2>&1; then
  printf 'error: tag not found in the ledger repository: %s\n' "$TAG" >&2
  exit 3
fi

FAIL_LIST=""
vfail() { FAIL_LIST="${FAIL_LIST}verify_fail: $1"$'\n'; }
FAILS=0
fail_one() { vfail "$1"; FAILS=$((FAILS + 1)); }

TMP="$(mktemp -d /tmp/as-update-verify.XXXXXX)" || { printf 'error: mktemp failed\n' >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT

# ---- ledger repository ----
if ul_ledger_own_repo; then
  ul_kv ledger_repo own
else
  ul_kv ledger_repo missing
  fail_one "ledger has no git repository of its own — rollback and verification are unsafe"
fi

# ---- managed files vs assets ----
total=0
mismatch=0
for rel in $(ul_managed_files); do
  total=$((total + 1))
  if [ "$rel" = ".gitignore" ]; then
    _a="$(ul_gitignore_managed_region "$ASSETS/.gitignore")"
    _b="$(ul_gitignore_managed_region "$WS/.gitignore")"
    if [ "$_a" != "$_b" ]; then
      mismatch=$((mismatch + 1))
      fail_one ".gitignore managed region differs from the asset"
    fi
  else
    if ! cmp -s "$ASSETS/$rel" "$WS/$rel" 2>/dev/null; then
      mismatch=$((mismatch + 1))
      fail_one "$rel is not byte-identical to the asset"
    fi
  fi
done
ul_kv managed_files "$total"
ul_kv managed_mismatch "$mismatch"

# ---- version marker + architecture snapshot ----
_mv="$(ul_marker_version)"
ul_kv marker_version "${_mv:-<none>}"
if [ "$_mv" != "$RECORDED" ]; then
  fail_one ".agentspace-version.json version is '${_mv:-<none>}', recorded version is '$RECORDED'"
fi
_arch_ref="$VERSIONS/v$RECORDED/architecture.json"
if [ ! -f "$_arch_ref" ]; then
  fail_one "no architecture archive for the recorded version v$RECORDED"
elif cmp -s "$_arch_ref" "$WS/.agentspace-architecture.json" 2>/dev/null; then
  ul_kv architecture match
else
  ul_kv architecture differ
  fail_one ".agentspace-architecture.json differs from versions/v$RECORDED/architecture.json"
fi

# ---- AGENTS.md: the sections the workspace owns survive the update ----
# A section is workspace content when it is neither a state block nor managed
# by the plugin — neither in the canonical asset, nor at the pre-update version,
# where the tag's architecture snapshot lists the managed sections. The three
# user-owned sections and every custom section must still exist, paired by
# heading key so a renamed heading still finds its former body: a custom
# section with a byte-identical body, a user-owned one with the lines the
# workspace wrote unchanged. A section the plugin managed before the update may be
# reworded, renamed or removed by the release (sync-agents-md reduces a removed
# one to its heading and the workspace's additions), and the mode and edition
# blocks are state: the edition block legitimately disappears (light → full).
# A user-owned section is compared by the workspace's own lines — the plugin's
# guidance and placeholder inside it follow the asset (ul_agents_own_lines);
# without the baselines (--synced) the verifier cannot tell a renewed guidance
# line from a user edit and refuses to vouch for the file.
asset_keys=""
tag_managed=""
owned_by_workspace() {
  ul_state_key "$1" && return 1
  ul_user_owned_key "$1" && return 0
  if ul_key_managed "$1" "$asset_keys"; then return 1; fi
  if printf '%s\n' "$tag_managed" | grep -Fqx -- "$1"; then return 1; fi
  return 0
}
if [ "$CURRENT" -eq 0 ]; then
  if git -C "$WS" show "$TAG:AGENTS.md" > "$TMP/AGENTS.at-tag.md" 2>/dev/null; then
  ul_md_headings "$TMP/AGENTS.at-tag.md" > "$TMP/tag.headings"
  ul_md_headings "$WS/AGENTS.md" > "$TMP/ws.headings"
  asset_keys="$(ul_asset_heading_keys)"
  if git -C "$WS" show "$TAG:.agentspace-architecture.json" > "$TMP/arch.at-tag.json" 2>/dev/null; then
    tag_managed="$(ul_arch_agents_section_keys "$TMP/arch.at-tag.json")"
  fi
  user_fail=0
  preserved=0
  while IFS=$'\t' read -r _n oldh; do
    [ -n "$oldh" ] || continue
    key="$(ul_heading_key "$oldh")"
    if ! owned_by_workspace "$key"; then continue; fi
    newh="$(ul_md_heading_by_key "$TMP/ws.headings" "$key")"
    if [ -z "$newh" ]; then
      fail_one "user-owned AGENTS.md section missing: $oldh"
      ul_user_owned_key "$key" && user_fail=1
      continue
    fi
    if [ "$oldh" != "$newh" ]; then ul_kv agents_md_heading_renamed "$oldh -> $newh"; fi
    # the workspace's own lines must come through unchanged; the plugin's text
    # inside the section (guidance, placeholder) may follow the asset
    old_body="$(ul_agents_own_lines "$TMP/AGENTS.at-tag.md" "$key" "$TMP" "$ASSETS/AGENTS.md" ${SYNCED[@]+"${SYNCED[@]}"})" \
      || { fail_one "cannot read the user-owned AGENTS.md section $newh"; continue; }
    new_body="$(ul_agents_own_lines "$WS/AGENTS.md" "$key" "$TMP" "$ASSETS/AGENTS.md" ${SYNCED[@]+"${SYNCED[@]}"})" \
      || { fail_one "cannot read the user-owned AGENTS.md section $newh"; continue; }
    if [ "$old_body" != "$new_body" ]; then
      fail_one "user-owned AGENTS.md section changed: $newh"
      ul_user_owned_key "$key" && user_fail=1
      continue
    fi
    if ! ul_user_owned_key "$key"; then preserved=$((preserved + 1)); fi
  done < "$TMP/tag.headings"
  if [ "$user_fail" -eq 0 ]; then ul_kv agents_md_user_sections match; else ul_kv agents_md_user_sections differ; fi
  ul_kv agents_md_sections_preserved "$preserved"
  # a section only the working tree has: informational, the update may create it
  while IFS=$'\t' read -r _n newh; do
    [ -n "$newh" ] || continue
    key="$(ul_heading_key "$newh")"
    if ! owned_by_workspace "$key"; then continue; fi
    [ -z "$(ul_md_heading_by_key "$TMP/tag.headings" "$key")" ] || continue
    ul_kv agents_md_new_section "$newh"
  done < "$TMP/ws.headings"
else
  ul_kv agents_md_user_sections unknown
  fail_one "cannot read AGENTS.md at $TAG"
fi
else
  ul_kv agents_md_user_sections "not-checked (--current)"
fi

# ---- light -> full: the edition block is gone ----
# The update always installs the full asset, so a light workspace is a full
# one afterwards — an edition block must not survive the update in any shape.
# A block on a workspace that was light at the tag means the module files were
# expanded while AGENTS.md stayed the light one; a block on any other
# workspace means the file was not brought to the full shape at all.
_ed_then="$(ul_agents_edition "$TMP/AGENTS.at-tag.md")"
_ed_now=""
[ -f "$WS/AGENTS.md" ] && _ed_now="$(ul_agents_edition "$WS/AGENTS.md")"
ul_kv agents_md_edition "${_ed_now:-full}"
if [ "$_ed_then" = light ] && [ "$_ed_now" = light ]; then
  fail_one "the workspace was light and AGENTS.md still carries its light edition block — the module files were expanded without the AGENTS.md sync"
elif [ "$_ed_now" = light ]; then
  fail_one "AGENTS.md carries a light edition block after an update that did not start from a light workspace — the file was not brought to the full shape"
fi

# ---- broken links: no new ones ----
ul_broken_links worktree > "$TMP/links.now" 2>/dev/null || true
ul_broken_links tree "$TAG" > "$TMP/links.then" 2>/dev/null || true
ul_asset_broken_links > "$TMP/links.shipped.all" 2>/dev/null || true
# Only a file the update installed (absent at <TAG>) may subtract its shipped
# broken links — that is the expansion case. A file that already existed at
# the tag is covered by links.then for its day-one links; a broken link the
# release introduced into it must be reported.
: > "$TMP/links.shipped"
while IFS=$'\t' read -r _sf _st; do
  [ -n "$_sf" ] || continue
  if git -C "$WS" cat-file -e "$TAG:$_sf" 2>/dev/null; then continue; fi
  printf '%s\t%s\n' "$_sf" "$_st" >> "$TMP/links.shipped"
done < "$TMP/links.shipped.all"
# Files that moved since <TAG> (e.g. a layout migration verb) must keep their
# day-one broken-link identity: pre-existing <file>\t<target> lines in renamed
# files are aliased to the new path so a pure directory move never turns an old
# broken link into a "new" one. New files (no rename source) and changed targets
# are never aliased away.
cp "$TMP/links.then" "$TMP/links.then.aliased"
git -C "$WS" diff --name-status -M --find-renames=40% -z "$TAG" -- '*.md' > "$TMP/renames.z" 2>/dev/null || true
python3 - "$TMP/renames.z" "$TMP/links.then" "$TMP/links.then.aliased" <<'PYREN'
import sys
from pathlib import Path
toks = Path(sys.argv[1]).read_bytes().decode("utf-8", errors="replace").split("\0")
mapping = {}
i = 0
while i < len(toks):
    st = toks[i]
    if not st:
        i += 1
        continue
    if st.startswith(("R", "C")):
        if i + 2 >= len(toks):
            break
        old_p, new_p = toks[i + 1], toks[i + 2]
        if st.startswith("R") and old_p != new_p:
            mapping[old_p] = new_p
        i += 3
    else:
        i += 2
out = []
for line in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines():
    if "\t" not in line:
        continue
    f, t = line.split("\t", 1)
    out.append(f + "\t" + t)
    if f in mapping:
        out.append(mapping[f] + "\t" + t)
Path(sys.argv[3]).write_text("\n".join(out) + ("\n" if out else ""), encoding="utf-8")
PYREN
grep -Fvx -f "$TMP/links.then.aliased" "$TMP/links.now" 2>/dev/null | grep -Fvx -f "$TMP/links.shipped" > "$TMP/links.new" 2>/dev/null || true
n_links=0
while IFS=$'\t' read -r _f _t; do
  [ -n "$_f" ] || continue
  n_links=$((n_links + 1))
  FAIL_LIST="${FAIL_LIST}new_broken_link: $_f -> $_t"$'\n'
  FAILS=$((FAILS + 1))
done < "$TMP/links.new"
ul_kv new_broken_links "$n_links"
n_now=0
[ -f "$TMP/links.now" ] && n_now="$(grep -c . "$TMP/links.now" 2>/dev/null || true)"
n_then=0
[ -f "$TMP/links.then" ] && n_then="$(grep -c . "$TMP/links.then" 2>/dev/null || true)"
ul_kv current_broken_links "${n_now:-0}"
ul_kv pre_existing_broken_links "${n_then:-0}"

# ---- sync enforcement: with a declared baseline, the workspace's managed
# text and the asset's must name each other — every managed line the asset
# dropped must be gone from it, and every managed line the asset adds must be
# present in it. A survivor of the first direction, or a stranger to the
# second, means the sync never ran or only partly did, while the markers
# already claim the new version. Workspace additions after the marker that
# duplicate a dropped line are the one false-positive shape of the first
# direction — confirm against the changelog before treating this as an update
# failure. ----
n_dropped=0
n_missing=0
if [ -f "$WS/AGENTS.md" ] && [ "${#SYNCED[@]}" -gt 0 ]; then
  for _baseline in ${SYNCED[@]+"${SYNCED[@]}"}; do
    if [ ! -f "$_baseline" ]; then
      fail_one "sync baseline not found: $_baseline"
      continue
    fi
    # Three line lists in one form (comments stripped, trimmed, CR ignored,
    # blank lines out): the baseline's and the asset's managed text with their
    # user-owned and state sections left out, and the workspace's managed text.
    ul_md_headings "$_baseline" > "$TMP/b.headings"
    _b_skip=""
    while IFS=$'\t' read -r _s _h; do
      _bk="$(ul_heading_key "$_h")"
      if ul_user_owned_key "$_bk" || ul_state_key "$_bk"; then _b_skip="$_b_skip$_s"$'\n'; fi
    done < "$TMP/b.headings"
    ul_md_managed_lines "$_baseline" "$_b_skip" > "$TMP/b.lines" || true
    ul_md_headings "$ASSETS/AGENTS.md" > "$TMP/a.headings"
    _a_skip=""
    while IFS=$'\t' read -r _s _h; do
      _ak="$(ul_heading_key "$_h")"
      if ul_user_owned_key "$_ak" || ul_state_key "$_ak"; then _a_skip="$_a_skip$_s"$'\n'; fi
    done < "$TMP/a.headings"
    ul_md_managed_lines "$ASSETS/AGENTS.md" "$_a_skip" > "$TMP/a.lines" || true
    # The workspace's unmanaged set comes from the asset's headings: a plugin
    # section the release removed is "unknown to the asset" there, and its
    # lines must stay in the dropped-line check below.
    ul_md_managed_lines "$WS/AGENTS.md" "$(ul_md_unmanaged_linenos "$WS/AGENTS.md")" > "$TMP/w.lines" || true
    while IFS= read -r _l; do
      [ -n "$_l" ] || continue
      if grep -Fqx -- "$_l" "$TMP/a.lines"; then continue; fi
      grep -Fqx -- "$_l" "$TMP/w.lines" || continue
      n_dropped=$((n_dropped + 1))
      fail_one "baseline managed line survives but the asset dropped it (sync skipped or incomplete): $_l"
    done < "$TMP/b.lines"
    # The converse: every managed line of the asset must be in the workspace's
    # managed text. Without it a release that only adds managed lines makes a
    # skipped sync indistinguishable from a ran one.
    while IFS= read -r _l; do
      [ -n "$_l" ] || continue
      if ! grep -Fqx -- "$_l" "$TMP/w.lines"; then
        n_missing=$((n_missing + 1))
        fail_one "asset managed line is not in the workspace (sync skipped or incomplete): $_l"
      fi
    done < "$TMP/a.lines"
  done
fi
ul_kv sync_dropped_refs "$n_dropped"
ul_kv sync_missing_refs "$n_missing"

# ---- retired tokens ----
n_retired=0
if [ "${#RETIRED[@]}" -gt 0 ]; then
  while IFS=$'\t' read -r _f _c _imm; do
    [ -n "$_f" ] || continue
    if [ "$_imm" = "immutable" ]; then
      ul_kv retired_ref_immutable "$_f ($_c)"
    else
      ul_kv retired_ref "$_f ($_c)"
      n_retired=$((n_retired + 1))
      FAILS=$((FAILS + 1))
    fi
  done <<< "$(ul_refscan "${RETIRED[@]}")"
fi
if [ "${#RETIRED[@]}" -gt 0 ]; then
  ul_kv retired_refs "$n_retired"
else
  ul_kv retired_refs "none (no --retired tokens supplied)"
fi

# ---- doctor: only [0] (uncommitted update work) and [15] (history audit) may
# report issues at this point of the flow ----
if [ -f "$WS/scripts/doctor.sh" ]; then
  bash "$WS/scripts/doctor.sh" > "$TMP/doctor.out" 2>&1 || true
  # doctor.sh warn() prints two leading spaces — the shape is a contract;
  # matched loosely here, with the message offset taken from the match itself.
  awk '
    /^\[[0-9]+\] / { s = $0; sub(/^\[/, "", s); sub(/\].*/, "", s); cur = s; next }
    /^[[:space:]]*\[issue\] / { match($0, /\[issue\] /); print cur "\t" substr($0, RSTART + RLENGTH) }
  ' "$TMP/doctor.out" > "$TMP/doctor.issues"
  n_doctor=0
  while IFS=$'\t' read -r _num _msg; do
    [ -n "$_num" ] || continue
    case "$_num" in 0|15) continue ;; esac
    n_doctor=$((n_doctor + 1))
    fail_one "doctor check [$_num]: $_msg"
  done < "$TMP/doctor.issues"
  ul_kv doctor "$n_doctor blocking issue(s) outside [0]/[15]"
else
  ul_kv doctor "doctor.sh missing"
  fail_one "scripts/doctor.sh is missing"
fi

# ---- informational: workspace text inside the plugin-managed area of
# AGENTS.md that the canonical asset does not have. Every workspace-owned
# section is left out, so the lines are the ones the agent must judge:
# intended by a changelog block, or a deliberate customization ----
if [ -f "$WS/AGENTS.md" ]; then
  while IFS= read -r _line; do
    [ -n "$_line" ] || continue
    ul_kv managed_drift "$_line"
  done <<< "$(ul_agents_drift "$WS/AGENTS.md" "$TMP")"
fi

if [ "$FAILS" -gt 0 ]; then
  printf '%s' "$FAIL_LIST"
  printf 'failures: %s\n' "$FAILS"
  printf 'VERIFY: FAIL\n'
  exit 1
fi
printf 'VERIFY: PASS\n'
