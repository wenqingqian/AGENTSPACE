#!/usr/bin/env bash
set -euo pipefail

# update-assets.sh — deterministic file operations for a workspace update.
# Usage: update-assets.sh <PROJECT_ROOT> <verb> [args] [--dry-run]
#
# Verbs:
#   replace                            install the plugin-managed files (scripts/, templates/, .gitignore)
#   expand-light                       create the module files a light workspace is missing
#   sync-agents-md --baseline <file>   rebuild AGENTS.md from the asset, keeping workspace-owned content
#   relocate <src> <dst>               move a path inside the ledger (idempotent)
#   rewrite-path <old> <new>           replace a path token in tracked text files
#   prune <recorded-version>           delete managed files the newest archive no longer declares
#   rollback <tag>                     return the ledger to the tagged pre-update state
#
# Writing verbs require the ledger to own its git repository and HEAD to carry a
# rollback tag (pre-update-v*); every write is atomic and serialized by the
# workspace lock. --dry-run performs the same checks, prints the same actions
# prefixed DRY-RUN and writes nothing. Changed paths are printed once as
# 'CHANGED <rel>' at the end — that list is the staging manifest of the update
# commit, so it must stay the last block of the output.

usage() {
  printf 'Usage: update-assets.sh <PROJECT_ROOT> <verb> [args] [--dry-run]\n' >&2
  printf 'Verbs: replace | expand-light | sync-agents-md --baseline <file>\n' >&2
  printf '       relocate <src> <dst> | rewrite-path <old> <new>\n' >&2
  printf '       prune <recorded-version> | rollback <tag>\n' >&2
  exit 3
}

[ "$#" -ge 2 ] || usage
UL_PROJECT_ROOT="$1"
VERB="$2"
shift 2
DRY=0
BASELINE=""
ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1; shift ;;
    --baseline)
      [ "$#" -ge 2 ] || usage
      BASELINE="$2"; shift 2 ;;
    --*) printf 'error: unknown option: %s\n' "$1" >&2; exit 3 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/update-lib.sh"

if [ ! -d "$WS" ] || [ ! -d "$WS/scripts" ]; then
  printf 'error: not an AGENTSPACE workspace: %s (no scripts/)\n' "$WS" >&2
  exit 1
fi

CHANGED=""
add_changed() { CHANGED="${CHANGED}$1"$'\n'; }

print_changed() {
  local pre=""
  if [ "$DRY" -eq 1 ]; then pre="DRY-RUN "; fi
  printf '%s' "$CHANGED" | PRE="$pre" awk 'NF && !seen[$0]++ { print ENVIRON["PRE"] "CHANGED " $0 }'
}

# The ledger must own its history: without its own .git every git command
# below silently operates on the host repository.
require_own_repo() {
  if ! ul_ledger_own_repo; then
    printf 'error: ledger has no git repository of its own: %s — update and rollback need one\n' "$WS" >&2
    exit 1
  fi
}

# rollback tag at HEAD: the only thing that makes an interrupted update
# recoverable, so it is a hard precondition of every writing verb.
require_rollback_tag_at_head() {
  local tags t found=0
  tags="$(git -C "$WS" tag --points-at HEAD 2>/dev/null || true)"
  while IFS= read -r t; do
    case "$t" in pre-update-v*) found=1 ;; esac
  done <<< "$tags"
  if [ "$found" -ne 1 ]; then
    printf 'error: no pre-update tag at HEAD — create the rollback tag first (git -C %s tag pre-update-v<current> HEAD)\n' "$WS" >&2
    exit 1
  fi
}

# Write <src> (an asset file) over <dst>, atomically. New scripts get mode 755;
# everything else keeps the target mode (or 644 for a new file).
install_asset() {
  local src="$1" dst="$2" rel="$3" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
  cat "$src" > "$tmp" || { rm -f "$tmp"; as_die "cannot read asset: $src"; }
  case "$rel" in scripts/*) chmod 755 "$tmp" ;; *) chmod 644 "$tmp" ;; esac
  mkdir -p "$(dirname "$dst")"
  as_atomic_write "$dst" "$tmp"
  case "$rel" in scripts/*) chmod 755 "$dst" ;; esac
}

cmd_replace() {
  local rel tmp merged current n_marker
  # The asset's own .gitignore decides which of its lines are managed and which
  # are the user's; without exactly one marker that split is undefined and the
  # next update would misclassify user rules as managed text.
  n_marker="$(ul_gitignore_marker_count "$ASSETS/.gitignore")"
  [ "$n_marker" = "1" ] || as_die "asset .gitignore must carry the region marker exactly once (found $n_marker): $ASSETS/.gitignore"
  for rel in scripts templates .gitignore; do
    if [ -L "$WS/$rel" ]; then as_die "refusing to write through a symlink: $rel"; fi
  done
  for rel in $(ul_managed_files); do
    if [ -L "$WS/$rel" ]; then as_die "refusing to write through a symlink: $rel"; fi
  done
  for rel in $(ul_managed_files); do
    if [ "$rel" = ".gitignore" ]; then continue; fi
    if [ -f "$WS/$rel" ] && cmp -s "$ASSETS/$rel" "$WS/$rel"; then
      printf 'same %s\n' "$rel"
      continue
    fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN replaced %s\n' "$rel"
    else
      install_asset "$ASSETS/$rel" "$WS/$rel" "$rel"
      printf 'replaced %s\n' "$rel"
    fi
    add_changed "$rel"
  done
  # .gitignore: the asset's managed region plus the workspace's user region.
  merged="$(ul_gitignore_merged "$WS/.gitignore")"
  current="$(cat "$WS/.gitignore" 2>/dev/null || true)"
  ul_kv gitignore_user_lines "$(ul_gitignore_user_line_count "$WS/.gitignore")"
  if [ -f "$WS/.gitignore" ] && [ "$merged" = "$current" ]; then
    printf 'same .gitignore\n'
    replace_unmanaged_present
    return 0
  fi
  if [ "$DRY" -eq 1 ]; then
    printf 'DRY-RUN replaced .gitignore\n'
  else
    tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
    printf '%s\n' "$merged" > "$tmp" || { rm -f "$tmp"; as_die "cannot write .gitignore"; }
    chmod 644 "$tmp"
    as_atomic_write "$WS/.gitignore" "$tmp"
    printf 'replaced .gitignore\n'
  fi
  add_changed .gitignore
  replace_unmanaged_present
  return 0
}

# Files under the managed directories that no asset declares are never
# touched by the update; surface them so the plan and the rehearsal record
# carry them instead of letting stale plugin files linger silently. The
# managed set is materialized first: grep -q's early exit in a live pipeline
# SIGPIPEs the writer, and pipefail would read that as "not managed".
replace_unmanaged_present() {
  local managed
  managed="$(ul_managed_files)"
  git -C "$WS" ls-files -z --cached --others --exclude-standard -- scripts templates 2>/dev/null |
    while IFS= read -r -d '' _s; do
      if ! grep -Fqx -- "$_s" <<< "$managed"; then ul_kv unmanaged-present "$_s"; fi
    done
  return 0
}

cmd_expand_light() {
  local rel dir tmp
  for rel in iterations.md exp.md exp/index.md data.md examples.md utils.md tests.md notes.md register.md handoff/index.md; do
    if [ -f "$WS/$rel" ]; then
      printf 'kept %s\n' "$rel"
      continue
    fi
    if [ ! -f "$ASSETS/$rel" ]; then as_die "asset missing for expand-light: $rel"; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN created %s\n' "$rel"
    else
      install_asset "$ASSETS/$rel" "$WS/$rel" "$rel"
      printf 'created %s\n' "$rel"
    fi
    add_changed "$rel"
  done
  for dir in iterations exp/todo exp/doing exp/done data examples utils tests notes handoff; do
    if [ -d "$WS/$dir" ]; then continue; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN created %s/\n' "$dir"
    else
      mkdir -p "$WS/$dir"
      printf 'created %s/\n' "$dir"
    fi
    add_changed "$dir"
  done
  for dir in exp/todo exp/doing exp/done examples utils tests notes; do
    if [ -f "$WS/$dir/.gitkeep" ]; then continue; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN created %s/.gitkeep\n' "$dir"
    else
      mkdir -p "$WS/$dir"
      tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
      chmod 644 "$tmp"
      as_atomic_write "$WS/$dir/.gitkeep" "$tmp"
      printf 'created %s/.gitkeep\n' "$dir"
    fi
    add_changed "$dir/.gitkeep"
  done
  return 0
}

# Return the ledger to the commit a rollback tag names. Only valid while the
# update is still uncommitted (HEAD is the tagged commit); once the update has
# been committed, history has to be undone with git revert.
# The update is only allowed to start on a clean tree, so every untracked
# non-ignored file present here was created by the update and is removed.
# Ignored files are never touched (no -x): local experiment data stays. The
# lock and the temp directory this verb holds are excluded explicitly: a
# ledger without .gitignore (a light workspace) does not ignore them for git.
cmd_rollback() {
  local tag="$1" tagged head preview n t
  case "$tag" in
    pre-update-v*) ;;
    *) as_die "rollback: not a pre-update-v* tag: $tag" ;;
  esac
  tagged="$(git -C "$WS" rev-parse --verify --quiet "$tag^{commit}" 2>/dev/null || true)"
  [ -n "$tagged" ] || as_die "rollback: tag not found in the ledger repository: $tag"
  head="$(git -C "$WS" rev-parse --verify --quiet HEAD 2>/dev/null || true)"
  if [ -z "$head" ] || [ "$head" != "$tagged" ]; then
    as_die "rollback: HEAD has moved past $tag; undo the update commit with git revert instead"
  fi
  preview="$(git -C "$WS" clean -nd -e .scripts.lock -e '.scripts-tmp.*' 2>/dev/null || true)"
  # git clean -fd refuses to remove an embedded git repository and, when the
  # embedding directory is tracked, reports nothing at all: detect the shape
  # here and refuse before any mutation, instead of reporting a rollback that
  # leaves the ledger dirty.
  _nested=""
  while IFS= read -r _p; do
    case "$_p" in
      */) ;;
      *) continue ;;
    esac
    if [ -e "$WS/${_p%/}/.git" ]; then _nested="$_nested${_p%/}"$'\n'; fi
  done < <(git -C "$WS" ls-files --others --exclude-standard --directory 2>/dev/null)
  if [ -n "$_nested" ]; then
    as_die "rollback: untracked nested git repository present — git clean will not remove it; remove or commit it by hand first:
$(printf '%s' "$_nested")"
  fi
  # Everything the reset and the clean are about to touch, listed before the
  # mutation (in the dry-run and in the real run alike): one line per path the
  # dirty tree holds at this moment. Renames print as "old -> new", git's own
  # spelling.
  git -C "$WS" status --porcelain --untracked-files=all 2>/dev/null |
    while IFS= read -r _st; do
      [ -n "$_st" ] || continue
      ul_kv rollback_discard "$(printf '%s' "$_st" | cut -c4-)"
    done
  n=0
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    n=$((n + 1))
  done <<< "$preview"
  if [ "$DRY" -eq 1 ]; then
    printf 'DRY-RUN reset --hard %s (%s)\n' "$tag" "$(git -C "$WS" rev-parse --short "$tagged" 2>/dev/null || printf '%s' "$tagged")"
    while IFS= read -r t; do
      [ -n "$t" ] || continue
      printf 'DRY-RUN remove %s\n' "${t#Would remove }"
    done <<< "$preview"
    return 0
  fi
  git -C "$WS" reset --hard --quiet "$tagged" || as_die "rollback: reset to $tag failed"
  git -C "$WS" clean -fd --quiet -e .scripts.lock -e '.scripts-tmp.*' || as_die "rollback: removing untracked files failed"
  ul_kv rolled_back "$tag"
  ul_kv removed_untracked "$n"
  return 0
}

# ---- sync-agents-md ----
# Inputs: W = the workspace AGENTS.md, A = the canonical asset AGENTS.md,
# B = the baseline (the previous release's asset AGENTS.md).
# Output: A's preamble and A's sections in order, each followed by the
# workspace-owned sections that were placed after the corresponding section in
# W; sections W owns that follow no section of A go last.
#   mode block        A's heading + the workspace's value (workspace state)
#   user-owned        A's heading + the workspace's body
#   managed           A's text; the workspace lines neither B nor A knows are
#                     re-emitted once, after the additions marker
#   edition block     A's when A has one, none otherwise (light -> full)
#   workspace-owned   verbatim, including a plugin section a release removed
#                     when the workspace added lines to it (old heading,
#                     marker, additions)
# A line is a workspace addition when it is non-blank, sits in W's managed
# text (preamble or a section managed in A or B), and is in neither B's nor A's
# managed lines. Excluding A's lines is what makes a second run on the output a
# no-op: A's new wording is never mistaken for something the workspace wrote.
# A line added to the preamble is kept the same way, after A's preamble.
SYNC_SCRATCH=""
cmd_sync_agents_md() {
  local W="$WS/AGENTS.md" W_FILE="$WS/AGENTS.md" A="$ASSETS/AGENTS.md" B="$BASELINE" D
  local na=0 nw=0 nb=0 atotal=0 wtotal=0 i j k s e t node sp idx nk
  local key h r pkey heading_line wtext line removed coll_linenos="" a_user="" b_user="" renamed=""
  local n_replaced=0 n_add=0 n_mode="<none>" out_total final tmp
  local akey=() aline=() wkey=() wline=() bkey=()
  local banchor=() bhead=() bnode_of_w=() kids=() karr=() stack=()

  [ -f "$W" ] || as_die "sync-agents-md: workspace AGENTS.md not found: $W"
  [ -L "$W" ] && as_die "refusing to write through a symlink: AGENTS.md"
  [ -f "$A" ] || as_die "sync-agents-md: asset AGENTS.md not found: $A"
  [ -f "$B" ] || as_die "sync-agents-md: baseline not found: $B"
  for node in "$W" "$A" "$B"; do
    ul_md_fences_closed "$node" || as_die "sync-agents-md: unclosed \`\`\` fence in $node — close it first"
  done

  if [ "$DRY" -eq 1 ]; then
    SYNC_SCRATCH="$(mktemp -d /tmp/as-update-sync.XXXXXX)" || as_die "mktemp failed"
    trap 'rm -rf "$SYNC_SCRATCH"' EXIT
  else
    SYNC_SCRATCH="$AS_TMPDIR/sync"
    mkdir -p "$SYNC_SCRATCH"
  fi
  D="$SYNC_SCRATCH"

  # A UTF-8 BOM on the workspace file's first line would ride along as a
  # phantom workspace addition (it is in no baseline): everything below reads
  # a BOM-stripped copy; the original file is only compared and written at the
  # very end.
  W="$D/W.in"
  if [ "$(head -c 3 "$W_FILE" | LC_ALL=C grep -c $'\xef\xbb\xbf' || true)" = "1" ]; then
    tail -c +4 "$W_FILE" > "$W"
  else
    cat "$W_FILE" > "$W"
  fi

  # ---- headings ----
  ul_md_headings "$A" > "$D/A.headings"
  ul_md_headings "$W" > "$D/W.headings"
  ul_md_headings "$B" > "$D/B.headings"
  while IFS=$'\t' read -r s h; do
    na=$((na + 1)); aline[$na]="$s"; akey[$na]="$(ul_heading_key "$h")"
  done < "$D/A.headings"
  [ "$na" -gt 0 ] || as_die "sync-agents-md: asset AGENTS.md has no ## sections"
  while IFS=$'\t' read -r s h; do
    nw=$((nw + 1)); wline[$nw]="$s"; wkey[$nw]="$(ul_heading_key "$h")"
  done < "$D/W.headings"
  # Two workspace sections under one user-owned heading cannot both be kept —
  # the first would silently hide the second. Which one holds the real content
  # is not decidable here, so the sync stops.
  if [ "$nw" -gt 0 ]; then
    printf '%s\n' "${wkey[@]}" | while IFS= read -r k; do
      if ul_user_owned_key "$k"; then printf '%s\n' "$k"; fi
    done | sort | uniq -d > "$D/W.dupuser"
    if [ -s "$D/W.dupuser" ]; then
      as_die "sync-agents-md: the workspace AGENTS.md has a user-owned section heading more than once — merge them by hand first: $(head -1 "$D/W.dupuser")"
    fi
  fi
  while IFS=$'\t' read -r s h; do
    bkey[${#bkey[@]}]="$(ul_heading_key "$h")"
  done < "$D/B.headings"
  printf '%s\n' "${akey[@]}" | sort -u > "$D/A.keys"
  if [ "${#bkey[@]}" -gt 0 ]; then
    printf '%s\n' "${bkey[@]}" | sort -u > "$D/B.keys"
  else
    : > "$D/B.keys"
  fi
  # a baseline that shares no heading key with the asset is the wrong file
  if ! grep -Fqx -f "$D/B.keys" "$D/A.keys" 2>/dev/null; then
    as_die "sync-agents-md: baseline shares no heading with the asset — pass the previous release's AGENTS.md: $B"
  fi
  atotal="$(awk 'END { print NR + 0 }' "$A")"
  wtotal="$(awk 'END { print NR + 0 }' "$W")"

  # ---- known text: B's and A's non-blank lines outside their user-owned sections ----
  for ((i = 1; i <= na; i++)); do
    if ul_user_owned_key "${akey[$i]}"; then a_user="$a_user${aline[$i]}"$'\n'; fi
  done
  while IFS=$'\t' read -r s h; do
    if ul_user_owned_key "$(ul_heading_key "$h")"; then b_user="$b_user$s"$'\n'; fi
  done < "$D/B.headings"
  ul_md_outside_sections "$B" "$b_user" | grep -v '^[[:space:]]*$' > "$D/base.lines" || true
  ul_md_outside_sections "$A" "$a_user" | grep -v '^[[:space:]]*$' > "$D/target.lines" || true
  cat "$D/base.lines" "$D/target.lines" > "$D/known.lines"

  # ---- workspace additions, tagged with the ordinal of their W section ----
  # (ordinal 0 = the preamble). Sections whose additions are collected: every
  # section managed in A or in B — user-owned and state sections are not.
  while IFS=$'\t' read -r s h; do
    key="$(ul_heading_key "$h")"
    if ul_user_owned_key "$key"; then continue; fi
    if ul_state_key "$key"; then continue; fi
    if grep -Fqx -- "$key" "$D/A.keys" || grep -Fqx -- "$key" "$D/B.keys"; then
      coll_linenos="${coll_linenos}${s}"$'\n'
    fi
  done < "$D/W.headings"
  UL_KNOWN="$D/known.lines" UL_COLL="$coll_linenos" UL_ADD="$UL_AGENTS_ADD_MARKER" awk '
    BEGIN {
      m = split(ENVIRON["UL_COLL"], a, "\n")
      for (i = 1; i <= m; i++) if (a[i] != "") coll[a[i] + 0] = 1
      marker = ENVIRON["UL_ADD"]; keep = 1; idx = 0
    }
    FILENAME == ENVIRON["UL_KNOWN"] { known[$0] = 1; next }
    /^## / && !fence { idx++; keep = (FNR in coll); next }
    {
      if (/^[ \t]*(```|~~~)/) fence = !fence
      line = $0
      sub(/\r$/, "", line)
      if (keep && NF && line != "" && line != marker && !(line in known)) print idx "\t" line
    }
  ' "$D/known.lines" "$W" > "$D/additions"
  n_add="$(awk 'END { print NR + 0 }' "$D/additions")"

  # ---- composition helpers (they read W's heading tables above) ----
  # "<start> <end>" of the W section with heading key <k>; status 1 when absent.
  sync_w_range() {
    local kk="$1" jj=0
    while [ "$jj" -lt "$nw" ]; do
      jj=$((jj + 1))
      [ "${wkey[$jj]}" = "$kk" ] || continue
      if [ "$jj" -lt "$nw" ]; then printf '%s %s\n' "${wline[$jj]}" "$(( ${wline[$((jj + 1))]} - 1 ))"
      else printf '%s %s\n' "${wline[$jj]}" "$wtotal"; fi
      return 0
    done
    return 1
  }
  # W body of the section with heading key <k>, verbatim. A body that does not
  # end with a blank line gets one, so the heading that follows stays separated.
  sync_w_body() {
    local rr s2 e2
    rr="$(sync_w_range "$1")" || return 1
    s2="${rr% *}"; e2="${rr#* }"
    sed -n "$((s2 + 1)),${e2}p" "$W" | sync_end_with_blank
  }
  # Pass-through that guarantees the text ends with a blank line.
  sync_end_with_blank() {
    awk '{ print; last = $0 } END { if (NR > 0 && last !~ /^[[:space:]]*$/) print "" }'
  }
  # <section text> with the workspace additions in <add-file> appended: one
  # blank line, the marker, the additions in their order; the section's own
  # trailing blank lines follow them.
  sync_with_additions() {
    if [ -s "$1" ]; then
      UL_ADDF="$1" UL_ADD="$UL_AGENTS_ADD_MARKER" awk '
        FILENAME == ENVIRON["UL_ADDF"] { addition[++nadd] = $0; next }
        {
          if ($0 ~ /^[[:space:]]*$/) { blank[++nblank] = $0; next }
          while (nblank > 0) { print blank[nblank--] }
          print
        }
        END {
          if (nadd > 0) { print ""; print ENVIRON["UL_ADD"]; for (i = 1; i <= nadd; i++) print addition[i] }
          while (nblank > 0) { print blank[nblank--] }
        }
      ' "$1" "$2"
    else
      cat "$2"
    fi
  }

  # ---- A's preamble, then A's sections ----
  sed -n "1,$(( ${aline[1]} - 1 ))p" "$A" > "$D/a.preamble"
  : > "$D/add.preamble"
  while IFS=$'\t' read -r idx line; do
    [ -n "$idx" ] || continue
    [ "$idx" = "0" ] && printf '%s\n' "$line"
  done < "$D/additions" >> "$D/add.preamble"
  sync_with_additions "$D/add.preamble" "$D/a.preamble" > "$D/node.preamble"

  for ((i = 1; i <= na; i++)); do
    s="${aline[$i]}"; key="${akey[$i]}"
    if [ "$i" -lt "$na" ]; then e=$(( ${aline[$((i + 1))]} - 1 )); else e="$atotal"; fi
    heading_line="$(sed -n "${s}p" "$A")"
    sed -n "${s},${e}p" "$A" > "$D/a.$i"
    if [ "$key" = "$UL_AGENTS_MODE_HEADING" ]; then
      { printf '%s\n' "$heading_line"; sync_w_body "$key" || sed -n "$((s + 1)),${e}p" "$A"; } > "$D/node.$i"
      n_mode="$(awk 'NR > 1 && NF { print; exit }' "$D/node.$i")"
      [ -n "$n_mode" ] || n_mode="<none>"
    elif ul_user_owned_key "$key"; then
      h="$(ul_md_heading_by_key "$D/W.headings" "$key")"
      if [ -n "$h" ]; then
        if [ "$h" != "$heading_line" ]; then renamed="${renamed}agents_md_heading_renamed: $h -> $heading_line"$'\n'; fi
        { printf '%s\n' "$heading_line"; sync_w_body "$key"; } > "$D/node.$i"
      else
        cp "$D/a.$i" "$D/node.$i"
      fi
    else
      : > "$D/add.$i"
      while IFS=$'\t' read -r idx line; do
        [ -n "$idx" ] || continue
        if [ "${wkey[$idx]:-}" = "$key" ]; then printf '%s\n' "$line"; fi
      done < "$D/additions" >> "$D/add.$i"
      sync_with_additions "$D/add.$i" "$D/a.$i" > "$D/node.$i"
      # "replaced" counts the managed sections whose text this run changes
      wtext=""
      if r="$(sync_w_range "$key")"; then wtext="$(sed -n "${r% *},${r#* }p" "$W")" || wtext=""; fi
      if [ "$(cat "$D/node.$i")" != "$wtext" ]; then n_replaced=$((n_replaced + 1)); fi
    fi
  done

  # ---- W's sections that A does not emit ----
  # An edition block that A lacks disappears (light -> full). A section A has
  # is already emitted above. Otherwise the section is workspace-owned: a
  # custom section verbatim, or — when the baseline still managed it — a plugin
  # section a release removed, reduced to its heading and its workspace additions.
  for ((j = 1; j <= nw; j++)); do
    bnode_of_w[$j]=0
    key="${wkey[$j]}"
    if [ "$key" = "$UL_AGENTS_EDITION_HEADING" ] && ! grep -Fqx -- "$key" "$D/A.keys"; then continue; fi
    if grep -Fqx -- "$key" "$D/A.keys"; then continue; fi
    s="${wline[$j]}"
    if [ "$j" -lt "$nw" ]; then e=$(( ${wline[$((j + 1))]} - 1 )); else e="$wtotal"; fi
    heading_line="$(sed -n "${s}p" "$W")"
    removed=0
    if ul_key_managed "$key" "$(cat "$D/B.keys")"; then
      removed=1
      : > "$D/add.b"
      while IFS=$'\t' read -r idx line; do
        [ -n "$idx" ] || continue
        if [ "$idx" = "$j" ]; then printf '%s\n' "$line"; fi
      done < "$D/additions" > "$D/add.b"
      # a section the plugin removed holds nothing of the workspace: it goes
      [ -s "$D/add.b" ] || continue
    fi
    nb=$((nb + 1))
    bhead[$nb]="$heading_line"
    bnode_of_w[$j]=$((na + nb))
    banchor[$nb]=0
    if [ "$removed" -eq 1 ]; then
      printf '%s\n' "$heading_line" > "$D/b.$nb"
      sync_with_additions "$D/add.b" "$D/b.$nb" | sync_end_with_blank > "$D/block.$nb"
    else
      sed -n "${s},${e}p" "$W" | sync_end_with_blank > "$D/block.$nb"
    fi
    # placement: after the output section corresponding to the nearest
    # preceding W section that has one (a section of A, or an earlier block)
    for ((k = j - 1; k >= 1; k--)); do
      pkey="${wkey[$k]}"
      if grep -Fqx -- "$pkey" "$D/A.keys"; then
        for ((t = 1; t <= na; t++)); do
          if [ "${akey[$t]}" = "$pkey" ]; then banchor[$nb]="$t"; break; fi
        done
        break
      fi
      if [ "${bnode_of_w[$k]}" -gt 0 ]; then banchor[$nb]="${bnode_of_w[$k]}"; break; fi
    done
  done

  # ---- assemble ----
  # Node ids: 1..na are A's sections, na+1..na+nb the workspace blocks. A
  # section is followed by the blocks anchored to it, each of those by its own.
  for ((j = 1; j <= nb; j++)); do
    node="${banchor[$j]}"
    if [ "$node" -gt 0 ]; then kids[$node]="${kids[$node]:-}$((na + j)) "; fi
  done
  out_total="$D/AGENTS.md"
  cat "$D/node.preamble" > "$out_total"
  sp=0
  for ((j = nb; j >= 1; j--)); do
    if [ "${banchor[$j]}" -eq 0 ]; then stack[$sp]=$((na + j)); sp=$((sp + 1)); fi
  done
  for ((i = na; i >= 1; i--)); do stack[$sp]="$i"; sp=$((sp + 1)); done
  while [ "$sp" -gt 0 ]; do
    sp=$((sp - 1)); node="${stack[$sp]}"
    if [ "$node" -le "$na" ]; then cat "$D/node.$node" >> "$out_total"; else cat "$D/block.$((node - na))" >> "$out_total"; fi
    nk=0
    for t in ${kids[$node]:-}; do karr[$nk]="$t"; nk=$((nk + 1)); done
    while [ "$nk" -gt 0 ]; do nk=$((nk - 1)); stack[$sp]="${karr[$nk]}"; sp=$((sp + 1)); done
  done
  # exactly one trailing newline
  final="$D/AGENTS.final"
  awk '{ if ($0 ~ /^[[:space:]]*$/) { tail++; next } while (tail > 0) { print ""; tail-- } print }' "$out_total" > "$final"

  ul_kv agents_md_sections_replaced "$n_replaced"
  printf '%s' "$renamed"
  for ((j = 1; j <= nb; j++)); do ul_kv agents_md_custom_sections "${bhead[$j]}"; done
  ul_kv agents_md_additions_kept "$n_add"
  ul_kv agents_md_mode "$n_mode"

  if cmp -s "$final" "$W_FILE"; then
    printf 'same AGENTS.md\n'
    return 0
  fi
  if [ "$DRY" -eq 1 ]; then
    printf 'DRY-RUN replaced AGENTS.md\n'
    add_changed AGENTS.md
    return 0
  fi
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
  cat "$final" > "$tmp"
  as_atomic_write "$WS/AGENTS.md" "$tmp"
  printf 'replaced AGENTS.md\n'
  add_changed AGENTS.md
  return 0
}

cmd_relocate() {
  local src="$1" dst="$2" comps sp dp s_exists=0 d_exists=0
  ul_rel_path_ok "$src" || as_die "relocate: source must be workspace-relative without '..': $src"
  ul_rel_path_ok "$dst" || as_die "relocate: destination must be workspace-relative without '..': $dst"
  comps="$(ul_symlink_components "$src")"
  if [ -n "$comps" ]; then
    as_die "relocate: source path goes through a symlink: $(printf '%s' "$comps" | tr '\n' ' ')"
  fi
  comps="$(ul_symlink_components "$dst")"
  if [ -n "$comps" ]; then
    as_die "relocate: destination path goes through a symlink: $(printf '%s' "$comps" | tr '\n' ' ')"
  fi
  sp="$WS/$src"
  dp="$WS/$dst"
  if [ -e "$sp" ]; then s_exists=1; fi
  if [ -e "$dp" ]; then d_exists=1; fi
  if [ "$s_exists" -eq 1 ] && [ "$d_exists" -eq 0 ]; then
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN relocated %s -> %s\n' "$src" "$dst"
    else
      mkdir -p "$(dirname "$dp")"
      mv "$sp" "$dp" || as_die "relocate: move failed ($src -> $dst)"
      printf 'relocated %s -> %s\n' "$src" "$dst"
    fi
    add_changed "$src"
    add_changed "$dst"
  elif [ "$s_exists" -eq 0 ] && [ "$d_exists" -eq 1 ]; then
    printf 'already %s\n' "$dst"
  elif [ "$s_exists" -eq 1 ] && [ "$d_exists" -eq 1 ]; then
    as_die "relocate refused: both $src and $dst exist — resolve the collision by hand first"
  else
    printf 'nothing\n'
  fi
  return 0
}

cmd_rewrite_path() {
  local old="$1" new="$2" rel n tmp _nonl
  [ -n "$old" ] || as_die "rewrite-path: empty path token"
  case "$old" in *$'\n'*|*$'\r'*) as_die "rewrite-path: path token must be a single line" ;; esac
  case "$new" in *$'\n'*|*$'\r'*) as_die "rewrite-path: replacement must be a single line" ;; esac
  ul_ledger_own_repo || as_die "rewrite-path: ledger has no git repository of its own"
  while IFS= read -r -d '' rel; do
    case "$rel" in scripts/*|plan/base/*) continue ;; esac
    [ -f "$WS/$rel" ] || continue
    if ul_is_binary "$WS/$rel"; then continue; fi
    n="$(grep -F -o -e "$old" -- "$WS/$rel" 2>/dev/null | wc -l | tr -d ' ' || true)"
    [ "${n:-0}" -gt 0 ] || continue
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN rewritten %s (%s)\n' "$rel" "$n"
    else
      tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
      # A file without a trailing newline keeps that shape: only the token
      # text is under contract here, not the file's last byte.
      _nonl=0
      if [ -n "$(tail -c 1 "$WS/$rel")" ]; then _nonl=1; fi
      UL_OLD="$old" UL_NEW="$new" UL_NONL="$_nonl" awk '
        function repl(s, old, new,   out, i) {
          out = ""
          while ((i = index(s, old)) > 0) {
            out = out substr(s, 1, i - 1) new
            s = substr(s, i + length(old))
          }
          return out s
        }
        { lines[NR] = repl($0, ENVIRON["UL_OLD"], ENVIRON["UL_NEW"]) }
        END {
          for (i = 1; i < NR; i++) print lines[i]
          if (NR > 0) { if (ENVIRON["UL_NONL"] == "1") printf "%s", lines[NR]; else print lines[NR] }
        }
      ' "$WS/$rel" > "$tmp" || { rm -f "$tmp"; as_die "rewrite-path: rewrite failed on $rel"; }
      as_atomic_write "$WS/$rel" "$tmp"
      printf 'rewritten %s (%s)\n' "$rel" "$n"
    fi
    add_changed "$rel"
  done < <(git -C "$WS" ls-files -z --cached --others --exclude-standard 2>/dev/null)
  return 0
}

cmd_prune() {
  local rec="$1" old_arch newest new_arch rel old_keys new_keys
  ul_ver_valid "$rec" || as_die "prune: recorded version must be N.N.N, got: $rec"
  old_arch="$VERSIONS/v$rec/architecture.json"
  [ -f "$old_arch" ] || as_die "prune: no architecture archive for v$rec"
  newest="$(ul_archives | tail -1)"
  [ -n "$newest" ] || as_die "prune: no architecture archive found"
  new_arch="$VERSIONS/v$newest/architecture.json"
  old_keys="$(ul_arch_managed_keys "$old_arch")"
  new_keys="$(ul_arch_managed_keys "$new_arch")"
  # The archive json is parsed by its pretty-printed indent; a reformatted or
  # reshaped snapshot would make prune a silent no-op. Refuse instead.
  if [ -f "$new_arch" ] && grep -q '"files"' "$new_arch" && [ -z "$new_keys" ]; then
    as_die "prune: no managed keys parsed from $new_arch (unexpected json shape)"
  fi
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    case "$rel" in scripts/*|templates/*) ;; *) continue ;; esac
    if printf '%s\n' "$new_keys" | grep -Fqx "$rel" 2>/dev/null; then continue; fi
    [ -e "$WS/$rel" ] || continue
    if [ -L "$WS/$rel" ]; then as_die "refusing to prune through a symlink: $rel"; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN pruned %s\n' "$rel"
    else
      rm -f "$WS/$rel" || as_die "prune: cannot remove $rel"
      printf 'pruned %s\n' "$rel"
    fi
    add_changed "$rel"
  done <<< "$old_keys"
  return 0
}

case "$VERB" in
  replace|expand-light) ;;
  sync-agents-md)
    [ "${#ARGS[@]}" -eq 0 ] || usage
    [ -n "$BASELINE" ] || usage
    ;;
  relocate|rewrite-path)
    [ "${#ARGS[@]}" -eq 2 ] || usage
    ;;
  prune|rollback)
    [ "${#ARGS[@]}" -eq 1 ] || usage
    ;;
  *) usage ;;
esac
[ -z "$BASELINE" ] || [ "$VERB" = "sync-agents-md" ] || usage

# The ledger must own its history for every verb, previews included: a
# --dry-run that reads a host repository would preview the wrong history.
require_own_repo
if [ "$DRY" -eq 0 ]; then
  # rollback checks its own tag (it names it, and the answer when HEAD moved is
  # git revert, not a new tag); every other verb needs one at HEAD.
  [ "$VERB" = "rollback" ] || require_rollback_tag_at_head
  as_lock
fi

case "$VERB" in
  replace) cmd_replace ;;
  expand-light) cmd_expand_light ;;
  sync-agents-md) cmd_sync_agents_md ;;
  relocate) cmd_relocate "${ARGS[0]}" "${ARGS[1]}" ;;
  rewrite-path) cmd_rewrite_path "${ARGS[0]}" "${ARGS[1]}" ;;
  prune) cmd_prune "${ARGS[0]}" ;;
  rollback) cmd_rollback "${ARGS[0]}" ;;
esac

print_changed
