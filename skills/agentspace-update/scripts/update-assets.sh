#!/usr/bin/env bash
set -euo pipefail

# update-assets.sh — deterministic file operations for a workspace update.
# Usage: update-assets.sh <PROJECT_ROOT> <verb> [args] [--dry-run]
#
# Verbs:
#   replace                            install the plugin-managed files (scripts/, templates/, .gitignore)
#   expand-light                       create the module files a light workspace is missing
#   sync-agents-md --baseline <file>   rebuild AGENTS.md from the asset, keeping workspace-owned content
#                                      (--baseline is repeatable: one per workspace edition the release ships)
#   seed <rel>                         copy an asset entry file to the same path in the
#                                      workspace when it is absent (idempotent)
#   relocate <src> <dst>               move a path inside the ledger (idempotent)
#   rewrite-path <old> <new>           replace a path token in tracked text files
#   retire-module <name>               remove a module that holds nothing; a module
#                                      with content is kept and registered as a
#                                      workspace module instead (idempotent)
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
  printf 'Verbs: replace | expand-light | sync-agents-md --baseline <file> [--baseline <file>...]\n' >&2
  printf '       seed <rel> | relocate <src> <dst> | rewrite-path <old> <new>\n' >&2
  printf '       retire-module <name> | prune <recorded-version> | rollback <tag>\n' >&2
  exit 3
}

[ "$#" -ge 2 ] || usage
UL_PROJECT_ROOT="$1"
VERB="$2"
shift 2
DRY=0
BASELINES=()
ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1; shift ;;
    --baseline)
      [ "$#" -ge 2 ] || usage
      BASELINES+=("$2"); shift 2 ;;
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
  local rel dir tmp pre
  # One ignored path makes git add refuse the whole manifest list: a created
  # path that git ignores is reported and never staged.
  exp_manifest() {  # <rel>
    if git -C "$WS" check-ignore -q -- "$1"; then
      if [ "$DRY" -eq 1 ]; then pre="DRY-RUN "; else pre=""; fi
      printf '%signored %s (gitignored — not part of the manifest)\n' "$pre" "$1"
    else
      add_changed "$1"
    fi
  }
  for rel in iterations.md iterations/index.md exp.md exp/index.md env.md notes.md register.md handoff/index.md; do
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
    exp_manifest "$rel"
  done
  for dir in iterations exp/todo exp/doing exp/done handoff; do
    if [ -d "$WS/$dir" ]; then continue; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN created %s/\n' "$dir"
    else
      mkdir -p "$WS/$dir"
      printf 'created %s/\n' "$dir"
    fi
    exp_manifest "$dir"
  done
  for dir in exp/todo exp/doing exp/done notes; do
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
    exp_manifest "$dir/.gitkeep"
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
# B = the baseline (the previous release's asset AGENTS.md). A release that
# ships more than one workspace edition names one baseline per edition: a
# workspace was one of them before the update, so every line any baseline knows
# is release text, never something the workspace wrote.
# Output: A's preamble and A's sections in order, each followed by the
# workspace-owned sections that were placed after the corresponding section in
# W; sections W owns that follow no section of A go last.
#   mode block        A's heading + the workspace's value (workspace state)
#   user-owned        A's heading + A's guidance + the workspace's own lines
#                     (the plugin's guidance and placeholder in the workspace
#                     copy are known text and follow the asset); the asset's
#                     section as it ships when the workspace wrote nothing there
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
# A fenced block in that text travels whole: kept with both fences when it
# holds a line neither B nor A knows, dropped whole when every line of it is
# release text — a delimiter line on its own is never the decision, because
# the baselines ship bare ``` delimiters of their own.
SYNC_SCRATCH=""
cmd_sync_agents_md() {
  local W="$WS/AGENTS.md" W_FILE="$WS/AGENTS.md" A="$ASSETS/AGENTS.md" B D
  local na=0 nw=0 nb=0 atotal=0 wtotal=0 i j k s e t node sp idx nk
  local key h r pkey heading_line wtext line removed coll_linenos="" a_user="" b_user="" renamed=""
  local n_replaced=0 n_add=0 n_user_kept=0 n_mode="<none>" out_total final tmp
  local akey=() aline=() wkey=() wline=() bi=0
  local banchor=() bhead=() bnode_of_w=() kids=() karr=() stack=()

  [ -f "$W" ] || as_die "sync-agents-md: workspace AGENTS.md not found: $W"
  [ -L "$W" ] && as_die "refusing to write through a symlink: AGENTS.md"
  [ -f "$A" ] || as_die "sync-agents-md: asset AGENTS.md not found: $A"
  for node in "$W" "$A"; do
    ul_md_fences_closed "$node" || as_die "sync-agents-md: unclosed \`\`\` fence in $node — close it first"
  done
  for B in ${BASELINES[@]+"${BASELINES[@]}"}; do
    [ -f "$B" ] || as_die "sync-agents-md: baseline not found: $B"
    ul_md_fences_closed "$B" || as_die "sync-agents-md: unclosed \`\`\` fence in $B — close it first"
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
  printf '%s\n' "${akey[@]}" | sort -u > "$D/A.keys"
  bi=0
  : > "$D/B.keys"
  for B in ${BASELINES[@]+"${BASELINES[@]}"}; do
    bi=$((bi + 1))
    ul_md_headings "$B" > "$D/B.headings.$bi"
    while IFS=$'\t' read -r _s _h; do
      [ -n "$_h" ] || continue
      ul_heading_key "$_h"
    done < "$D/B.headings.$bi" | sort -u > "$D/B.keys.$bi"
    # each baseline must be an AGENTS.md of this plugin: share at least one
    # section with the asset. Checked per file — a union would let one right
    # file launder a wrong one, and every line of a wrong file would then
    # count as release text.
    if ! grep -Fqx -f "$D/B.keys.$bi" "$D/A.keys" 2>/dev/null; then
      as_die "sync-agents-md: baseline shares no heading with the asset — pass the previous release's AGENTS.md: $B"
    fi
    cat "$D/B.keys.$bi" >> "$D/B.keys"
  done
  atotal="$(awk 'END { print NR + 0 }' "$A")"
  wtotal="$(awk 'END { print NR + 0 }' "$W")"

  # ---- known text: B's and A's non-blank lines outside their user-owned sections ----
  for ((i = 1; i <= na; i++)); do
    if ul_user_owned_key "${akey[$i]}"; then a_user="$a_user${aline[$i]}"$'\n'; fi
  done
  # one pass per baseline: its user-owned sections are located by line numbers
  # that only mean something inside that file
  : > "$D/base.lines"
  for B in ${BASELINES[@]+"${BASELINES[@]}"}; do
    b_user=""
    while IFS=$'\t' read -r s h; do
      if ul_user_owned_key "$(ul_heading_key "$h")"; then b_user="$b_user$s"$'\n'; fi
    done < <(ul_md_headings "$B")
    ul_md_outside_sections "$B" "$b_user" | grep -v '^[[:space:]]*$' >> "$D/base.lines" || true
  done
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
    /^## / && !inblk { idx++; keep = (FNR in coll); next }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[ \t]*(```|~~~)/) {
        # A fenced block travels whole: kept with both fences when it holds a
        # line the release does not know, dropped whole when every line of it
        # is release text. A delimiter on its own says nothing — the baselines
        # ship bare ``` lines too.
        if (!inblk) { inblk = 1; opener = line; nblk = 0; next }
        inblk = 0
        if (keep && nblk > 0) {
          print idx "\t" opener
          for (i = 1; i <= nblk; i++) print idx "\t" blk[i]
          print idx "\t" line
        }
        next
      }
      if (inblk) {
        if (keep && NF && line != "" && line != marker && !(line in known)) { nblk++; blk[nblk] = line }
        next
      }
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
        # A user-owned section holds two kinds of lines. The plugin's own —
        # its guidance and its placeholder — are whatever the asset and the
        # baselines hold for this section: they follow the asset like managed
        # text. Every other line is the workspace's and is kept, in its order.
        ul_agents_own_lines "$W" "$key" "$D" "$A" ${BASELINES[@]+"${BASELINES[@]}"} > "$D/own.$i"
        if [ ! -s "$D/own.$i" ]; then
          # nothing of the workspace here: the asset's section as it ships
          cp "$D/a.$i" "$D/node.$i"
        else
          # the asset's guidance: its body with the placeholder comment left out
          sed -n '2,$p' "$D/a.$i" | ul_strip_comment_blocks | ul_trim_blanks > "$D/guide.$i"
          { printf '%s\n' "$heading_line"; printf '\n'
            if [ -s "$D/guide.$i" ]; then cat "$D/guide.$i"; printf '\n'; fi
            cat "$D/own.$i"; } | sync_end_with_blank > "$D/node.$i"
          n_user_kept=$((n_user_kept + 1))
        fi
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
  ul_kv agents_md_user_sections_with_content "$n_user_kept"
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

# Copy one asset entry file to the same relative path in the workspace when it
# is absent. A content module a release adds starts from the shipped seed; an
# existing file is the workspace's (it may hold user content) and is never
# overwritten.
cmd_seed() {
  local rel="$1" dst
  ul_rel_path_ok "$rel" || as_die "seed: path must be workspace-relative without '..': $rel"
  case "$rel" in */*|.*) as_die "seed: only a top-level entry file is seeded (got $rel)" ;; esac
  case "$rel" in scripts/*|templates/*) as_die "seed: $rel is a plugin-managed file — replace installs those" ;; esac
  case "$rel" in AGENTS.md) as_die "seed: AGENTS.md is synced from the asset by sync-agents-md (baselines), never copied verbatim" ;; esac
  [ -f "$ASSETS/$rel" ] || as_die "seed: no asset file at $rel"
  dst="$WS/$rel"
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    printf 'already %s\n' "$rel"
    return 0
  fi
  if [ "$DRY" -eq 1 ]; then
    printf 'DRY-RUN created %s\n' "$rel"
  else
    install_asset "$ASSETS/$rel" "$dst" "$rel"
    printf 'created %s\n' "$rel"
  fi
  add_changed "$rel"
  return 0
}

# A built-in module a release retires (examples, tests, data, utils): an empty
# module is removed; a module that holds content is the workspace's — its entry
# file and directory stay and the module is registered as a workspace module
# in register.md, so no path becomes unreachable. Idempotent: an absent module
# is "already gone", a registered one "already registered".
# The one plugin-authored example line register.md ships ("> 示例: …") is
# inherited by every workspace (replace never installs register.md) and no
# update owns it. When the module it names is retired, the line must not keep
# the reference: refresh it to the asset's current wording. Only that line is
# touched; every other line stays byte-identical. Returns 0 when nothing
# matched, so a control module (the line names another module) is left alone.
# Usage: refresh_register_example <name>
refresh_register_example() {
  local name="$1" line tmp
  [ -f "$WS/register.md" ] || return 0
  [ -f "$ASSETS/register.md" ] || return 0
  line="$(awk '/^[[:space:]]*>[[:space:]]*示例:/ { print; exit }' "$ASSETS/register.md")"
  [ -n "$line" ] || return 0
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
  NAME="$name" NEWLINE="$line" awk '
    /^[[:space:]]*>[[:space:]]*示例:/ {
      if (index($0, ENVIRON["NAME"] ".md") > 0 || index($0, ENVIRON["NAME"] "/") > 0) {
        print ENVIRON["NEWLINE"]; hit = 1; next
      }
    }
    { print }
    END { exit(hit ? 0 : 1) }
  ' "$WS/register.md" > "$tmp" || { rm -f "$tmp"; return 0; }
  as_atomic_write "$WS/register.md" "$tmp"
  add_changed register.md
  return 0
}

# A built-in module a release retires (examples, tests, data, utils): a module
# that holds nothing is removed; a module that holds content is the workspace's
# — its entry file and directory stay and the module is registered as a
# workspace module in register.md, so no path becomes unreachable. "Holds
# content" is decided on entries and table rows, and both predicates fail
# closed: an unreadable entry file or directory refuses the removal. Idempotent:
# an absent module is "already gone", a registered one "already registered".
cmd_retire_module() {
  local name="$1" entry dir rows=0 paths="" npaths=0 today link tracked="" t
  [[ "$name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || as_die "retire-module: name must be lowercase alphanumeric/hyphen: $name"
  entry="$WS/$name.md"
  dir="$WS/$name"
  if [ ! -e "$entry" ] && [ ! -e "$dir" ]; then
    printf 'already gone %s\n' "$name"
    return 0
  fi
  if [ -f "$entry" ]; then
    if ! rows="$(as_content_rows "$entry")"; then
      as_die "retire-module: cannot count the table rows of $entry — refusing to treat the module as empty"
    fi
  fi
  if [ -d "$dir" ]; then
    if ! paths="$(as_module_paths "$dir")"; then
      as_die "retire-module: cannot list $dir — refusing to treat the module as empty"
    fi
    if [ -n "$paths" ]; then npaths="$(printf '%s\n' "$paths" | wc -l | tr -d ' ')"; fi
  fi
  if [ "$rows" -gt 0 ] || [ -n "$paths" ]; then
    if as_module_registered "$WS/register.md" "$name"; then
      printf 'kept %s (holds content: %s row(s), %s path(s); already registered)\n' "$name" "$rows" "$npaths"
      return 0
    fi
    link="[$name.md]($name.md)"
    if [ ! -f "$entry" ]; then link="-"; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN kept %s (holds content: %s row(s), %s path(s); would register in register.md)\n' "$name" "$rows" "$npaths"
      return 0
    fi
    today="$(as_today)"
    as_insert_row "$WS/register.md" "$SEC_REGISTERED" \
      "| $name | $(as_cell "迁移保留的模块(发布方不再内置)") | $link | $today |"
    add_changed register.md
    printf 'kept %s (holds content: %s row(s), %s path(s); registered as a workspace module)\n' "$name" "$rows" "$npaths"
    return 0
  fi
  tracked="$(git -C "$WS" ls-files -- "$name.md" "$name" 2>/dev/null || true)"
  if [ "$DRY" -eq 1 ]; then
    if as_module_registered "$WS/register.md" "$name"; then
      printf 'DRY-RUN retired %s (would remove its register.md row)\n' "$name"
    else
      printf 'DRY-RUN retired %s\n' "$name"
    fi
  else
    # the row goes before the files: a failed row removal deletes nothing, and
    # a row never outlives the module it describes
    if [ -f "$WS/register.md" ] && as_remove_row_name "$WS/register.md" "$SEC_REGISTERED" "$name"; then
      add_changed register.md
    fi
    # the directory first: if it still holds an entry the emptiness check could
    # not see, nothing is deleted and the entry file stays too
    if [ -d "$dir" ]; then
      rm -f "$dir/.gitkeep"
      if ! rmdir "$dir" 2>/dev/null; then
        as_die "retire-module: $dir still holds entries after the emptiness check — nothing was deleted; inspect it and retire it by hand"
      fi
    fi
    rm -f "$entry" || as_die "retire-module: cannot remove $entry"
    refresh_register_example "$name"
    printf 'retired %s\n' "$name"
  fi
  # a removed directory is not a git path: stage the tracked files (their
  # deletion), never the directory itself
  if [ -n "$tracked" ]; then
    while IFS= read -r t; do
      [ -n "$t" ] || continue
      add_changed "$t"
    done <<< "$tracked"
  fi
  return 0
}

cmd_relocate() {
  local src="$1" dst="$2" comps sp dp s_exists=0 d_exists=0 files="" moved="" f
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
    # the staging manifest names files, never directories: the tracked ones
    # under the source travel to their new paths
    files="$(git -C "$WS" ls-files -- "$src" 2>/dev/null || true)"
    # read the destination list BEFORE the move: an untracked file under the
    # source stops existing there after it, and only the tracked ones still
    # appear via the index
    moved="$(git -C "$WS" ls-files --cached --others --exclude-standard -- "$src" 2>/dev/null || true)"
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN relocated %s -> %s\n' "$src" "$dst"
    else
      mkdir -p "$(dirname "$dp")"
      mv "$sp" "$dp" || as_die "relocate: move failed ($src -> $dst)"
      printf 'relocated %s -> %s\n' "$src" "$dst"
    fi
    if [ -n "$files" ]; then
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        add_changed "$f"
      done <<< "$files"
    fi
    # files only, never the destination directory: a directory that is not a
    # git path makes `git add` refuse the whole manifest, and an all-ignored
    # source has nothing to stage at all
    if [ -n "$moved" ]; then
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        add_changed "$dst${f#"$src"}"
      done <<< "$moved"
    fi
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
  local old="$1" new="$2" rel n tmp _nonl hit=0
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
    hit=$((hit + 1))
  done < <(git -C "$WS" ls-files -z --cached --others --exclude-standard 2>/dev/null)
  # a verb line's result is one of CHANGED / already / nothing: saying nothing
  # matched keeps a rehearsal reading the line's output from treating an
  # already-clean workspace as a failed step
  if [ "$hit" -eq 0 ]; then printf 'nothing\n'; fi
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
    [ "${#BASELINES[@]}" -gt 0 ] || usage
    ;;
  seed|retire-module)
    [ "${#ARGS[@]}" -eq 1 ] || usage
    ;;
  relocate|rewrite-path)
    [ "${#ARGS[@]}" -eq 2 ] || usage
    ;;
  prune|rollback)
    [ "${#ARGS[@]}" -eq 1 ] || usage
    ;;
  *) usage ;;
esac
[ "${#BASELINES[@]}" -eq 0 ] || [ "$VERB" = "sync-agents-md" ] || usage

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
  seed) cmd_seed "${ARGS[0]}" ;;
  relocate) cmd_relocate "${ARGS[0]}" "${ARGS[1]}" ;;
  rewrite-path) cmd_rewrite_path "${ARGS[0]}" "${ARGS[1]}" ;;
  retire-module) cmd_retire_module "${ARGS[0]}" ;;
  prune) cmd_prune "${ARGS[0]}" ;;
  rollback) cmd_rollback "${ARGS[0]}" ;;
esac

print_changed
