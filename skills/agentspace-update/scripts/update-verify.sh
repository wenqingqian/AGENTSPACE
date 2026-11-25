#!/usr/bin/env bash
set -euo pipefail

# update-verify.sh — read-only convergence check after an update.
# Usage: update-verify.sh <PROJECT_ROOT> <RECORDED_VERSION> <TAG> [--retired <token>...] [--synced <baseline>...]
#
# Prints key: value lines, then VERIFY: PASS (exit 0) or VERIFY: FAIL (exit 1).
# <TAG> is the pre-update rollback tag: it supplies the state to compare against
# for the workspace-owned AGENTS.md sections and for the broken-link set.
# --retired tokens are path/id tokens the update was supposed to eliminate
# outside the immutable plan/base/ area. --synced names the changelog chain's
# agents-md-baseline.md files (repeatable): with one, every managed line the
# asset dropped must be gone from the workspace's managed text.
#
# Nothing under the workspace is written.

usage() {
  printf 'Usage: update-verify.sh <PROJECT_ROOT> <RECORDED_VERSION> <TAG> [--retired <token>...] [--synced <baseline>...]\n' >&2
  exit 3
}

[ "$#" -ge 3 ] || usage
UL_PROJECT_ROOT="$1"
RECORDED="$2"
TAG="$3"
shift 3
RETIRED=()
SYNCED=()
while [ "$#" -gt 0 ]; do
  case "$1" in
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
# user-owned sections and every custom section must still exist with a
# byte-identical body, paired by heading key so a renamed heading still finds
# its former body. A section the plugin managed before the update may be
# reworded, renamed or removed by the release (sync-agents-md reduces a removed
# one to its heading and the workspace's additions), and the mode and edition
# blocks are state: the edition block legitimately disappears (light → full).
asset_keys=""
tag_managed=""
owned_by_workspace() {
  ul_state_key "$1" && return 1
  ul_user_owned_key "$1" && return 0
  if ul_key_managed "$1" "$asset_keys"; then return 1; fi
  if printf '%s\n' "$tag_managed" | grep -Fqx -- "$1"; then return 1; fi
  return 0
}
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
    old_body="$(ul_md_body_by_key "$TMP/AGENTS.at-tag.md" "$key")"
    new_body="$(ul_md_body_by_key "$WS/AGENTS.md" "$key")"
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

# ---- broken links: no new ones ----
ul_broken_links worktree > "$TMP/links.now" 2>/dev/null || true
ul_broken_links tree "$TAG" > "$TMP/links.then" 2>/dev/null || true
grep -Fvx -f "$TMP/links.then" "$TMP/links.now" > "$TMP/links.new" 2>/dev/null || true
n_links=0
while IFS=$'\t' read -r _f _t; do
  [ -n "$_f" ] || continue
  n_links=$((n_links + 1))
  FAIL_LIST="${FAIL_LIST}new_broken_link: $_f -> $_t"$'\n'
  FAILS=$((FAILS + 1))
done < "$TMP/links.new"
ul_kv new_broken_links "$n_links"

# ---- sync enforcement: with a declared baseline, every managed line the
# asset dropped must be gone from the workspace's managed text; its survival
# means the sync never ran or only partly did, while the markers already
# claim the new version. Workspace additions after the marker that duplicate
# a dropped line are the one false-positive shape — confirm against the
# changelog before treating this as an update failure. ----
n_dropped=0
if [ -f "$WS/AGENTS.md" ] && [ "${#SYNCED[@]}" -gt 0 ]; then
  for _baseline in ${SYNCED[@]+"${SYNCED[@]}"}; do
    if [ ! -f "$_baseline" ]; then
      fail_one "sync baseline not found: $_baseline"
      continue
    fi
    ul_md_headings "$_baseline" > "$TMP/b.headings"
    _b_user=""
    while IFS=$'\t' read -r _s _h; do
      if ul_user_owned_key "$(ul_heading_key "$_h")"; then _b_user="$_b_user$_s"$'\n'; fi
    done < "$TMP/b.headings"
    ul_md_outside_sections "$_baseline" "$_b_user" | grep -v '^[[:space:]]*$' > "$TMP/b.lines" || true
    ul_md_headings "$ASSETS/AGENTS.md" > "$TMP/a.headings"
    _a_user=""
    while IFS=$'\t' read -r _s _h; do
      if ul_user_owned_key "$(ul_heading_key "$_h")"; then _a_user="$_a_user$_s"$'\n'; fi
    done < "$TMP/a.headings"
    ul_md_outside_sections "$ASSETS/AGENTS.md" "$_a_user" | grep -v '^[[:space:]]*$' > "$TMP/a.lines" || true
    ul_md_managed_lines "$WS/AGENTS.md" "$(ul_md_unmanaged_linenos "$WS/AGENTS.md")" > "$TMP/w.lines" || true
    while IFS= read -r _l; do
      [ -n "$_l" ] || continue
      if grep -Fqx -- "$_l" "$TMP/a.lines"; then continue; fi
      grep -Fqx -- "$_l" "$TMP/w.lines" || continue
      n_dropped=$((n_dropped + 1))
      fail_one "baseline managed line survives but the asset dropped it (sync skipped or incomplete): $_l"
    done < "$TMP/b.lines"
  done
fi
ul_kv sync_dropped_refs "$n_dropped"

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
ul_kv retired_refs "$n_retired"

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
