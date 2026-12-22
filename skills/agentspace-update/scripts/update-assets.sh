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
#   rename-schema                      rename structural schema (headings / columns /
#                                      status words / placeholders) to the English contracts
#   normalize-index                    rewrite index links file-relative and move misplaced
#                                      plan rows back into the main Plans table (idempotent)
#   notes-migrate                      add Status/Current to notes that lack them (idempotent)
#   plan-flatten                       move plan packages to flat plan/NNNN-slug/ and add Parent column (idempotent)
#   refresh-note-index                 rebuild notes.md Takeaways from each note's Current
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
  printf 'Verbs: replace | expand-light | plan-flatten | sync-agents-md --baseline <file> [--baseline <file>...]\n' >&2
  printf '       seed <rel> | relocate <src> <dst> | rewrite-path <old> <new>\n' >&2
  printf '       retire-module <name> | rename-schema | normalize-index\n' >&2
  printf '       notes-migrate | refresh-note-index | plan-flatten | prune <recorded-version> | rollback <tag>\n' >&2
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

# Cross-major upgrades are unsupported: v2.0 workspaces start fresh, so a v2
# update tool must refuse to mutate a v1 ledger even when called directly.
require_same_major() {
  [ "$VERB" = "rollback" ] && return 0
  local cur target cur_major target_major
  cur="$(ul_marker_version 2>/dev/null || true)"
  [ -n "$cur" ] || cur="0.1.0"
  target="$(python3 - "$ASSETS/.agentspace-architecture.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1])).get("version", "0.0.0"))
PY
)"
  cur_major="${cur%%.*}"
  target_major="${target%%.*}"
  if [ "$target_major" -ge 2 ] && [ "$cur_major" -lt "$target_major" ]; then
    printf 'error: cross-major update from v%s to v%s is unsupported; create a new workspace (no files were written)\n' "$cur" "$target" >&2
    exit 1
  fi
}
require_same_major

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
  for rel in scripts templates rule .gitignore; do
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
  for rel in iterations.md iterations/index.md env.md notes.md register.md handoff/index.md; do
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
  for dir in iterations handoff; do
    if [ -d "$WS/$dir" ]; then continue; fi
    if [ "$DRY" -eq 1 ]; then
      printf 'DRY-RUN created %s/\n' "$dir"
    else
      mkdir -p "$WS/$dir"
      printf 'created %s/\n' "$dir"
    fi
    exp_manifest "$dir"
  done
  for dir in notes; do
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
# The one plugin-authored example line register.md ships ("> Example: …") is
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
  line="$(awk '/^[[:space:]]*>[[:space:]]*(Example|示例):/ { print; exit }' "$ASSETS/register.md")"
  [ -n "$line" ] || return 0
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "mktemp failed under $AS_TMPDIR"
  NAME="$name" NEWLINE="$line" awk '
    /^[[:space:]]*>[[:space:]]*(Example|示例):/ {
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
  local name="$1" entry dir rows=0 paths="" npaths=0 today link tracked="" t reg_sec
  [[ "$name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || as_die "retire-module: name must be lowercase alphanumeric/hyphen: $name"
  entry="$WS/$name.md"
  dir="$WS/$name"
  reg_sec="$(as_register_section "$WS/register.md")"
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
    if as_module_registered "$WS/register.md" "$name" "$reg_sec"; then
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
    as_insert_row "$WS/register.md" "$reg_sec" \
      "| $name | $(as_cell "module kept by migration (no longer shipped by the plugin)") | $link | $today |"
    add_changed register.md
    printf 'kept %s (holds content: %s row(s), %s path(s); registered as a workspace module)\n' "$name" "$rows" "$npaths"
    return 0
  fi
  tracked="$(git -C "$WS" ls-files -- "$name.md" "$name" 2>/dev/null || true)"
  if [ "$DRY" -eq 1 ]; then
    if as_module_registered "$WS/register.md" "$name" "$reg_sec"; then
      printf 'DRY-RUN retired %s (would remove its register.md row)\n' "$name"
    else
      printf 'DRY-RUN retired %s\n' "$name"
    fi
  else
    # the row goes before the files: a failed row removal deletes nothing, and
    # a row never outlives the module it describes
    if [ -f "$WS/register.md" ] && as_remove_row_name "$WS/register.md" "$reg_sec" "$name"; then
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
    case "$rel" in scripts/*|plan/*/plan.md|plan/*/*/plan.md) continue ;; esac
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

# Rename the structural schema (section headings, table headers, status cells
# and lines, placeholder comments) to the English contracts. Only the exact
# strings below are touched: the mapping is the data contract, not a text
# translation, so user prose and user-written values stay byte-identical.
# scripts/ and plan/base/ are never rewritten (plan/base is immutable); a
# second run prints `nothing`. Usage: rename-schema
cmd_rename_schema() {
  local rel f tmp map n total=0 files tdir cnt
  ul_ledger_own_repo || as_die "rename-schema: ledger has no git repository of its own"
  # a preview must not need the workspace lock: temp files live in the ambient
  # TMPDIR; only a real write uses AS_TMPDIR (same filesystem as the ledger)
  if [ "$DRY" -eq 1 ]; then tdir="${TMPDIR:-/tmp}"; else tdir="$AS_TMPDIR"; fi
  map="$(mktemp "$tdir/as-schema.XXXXXX")" || as_die "rename-schema: mktemp failed"
  cat > "$map" <<'AS_SCHEMA_MAP'
H	Done (最近 10 条)	Done (last 10)
H	进行中	In progress
H	最近完成 (10 条)	Recently done (last 10)
H	相关迭代	Related iterations
H	已注册模块	Registered modules
H	Base 基准计划	Base plans
H	实验环境	Experiment environment
H	数据清单	Data inventory
H	工具清单	Tool inventory
H	实验问题与范围	Question and scope
H	假设与预期	Hypotheses and expectations
H	方案与配置	Design and configs
H	轮次	Rounds
H	关联	Links
H	结果	Result
H	data 产物清单	Data artifacts
H	日志	Log
H	项目上下文	Project context
H	当前状态 · 下一步	Current state · next steps
H	当前状态	Current state
H	本次会话	This session
H	下一步	Next steps
H	开放问题	Open questions
H	引用	References
H	目标	Goal
H	代码变更 (diff)	Code changes (diff)
H	相关实验	Related experiments
H	环境	Environment
H	运行记录	Run log
H	这是什么 / 何时使用	What this is / when to use
H	如何更新	How to update
H	索引	Index
H	结论	Conclusion
H	详情	Details
H	背景	Background
H	改动面声明	Change surface
H	方案与步骤	Approach and steps
H	方向	Direction
H	约束	Constraints
H	边界	Boundaries
H	用户审核记录	User review record
L	> 状态: todo	> Status: todo
L	> 状态: 进行中	> Status: in progress
L	> 状态: doing	> Status: doing
L	| ID | 计划 | 基准 | 创建日期 | 链接 |	| ID | Plan | Base | Created | Link |
L	| ID | 计划 | 状态 | 结果 | 完成日期 | 链接 |	| ID | Plan | Status | Result | Completed | Link |
L	| ID | 方向 | 状态 | 创建日期 | 链接 |	| ID | Direction | Status | Created | Link |
L	| ID | Plan | 内容 | 开始日期 | 链接 |	| ID | Plan | Summary | Started | Link |
L	| ID | Plan | 内容 | 结果 | 完成日期 | 链接 |	| ID | Plan | Summary | Result | Completed | Link |
L	| ID | Plan | 内容 | 状态 | 开始日期 | 完成日期 | 结果 | 链接 |	| ID | Plan | Summary | Status | Started | Completed | Result | Link |
L	| ID | 实验 | 创建日期 | 链接 |	| ID | Experiment | Created | Link |
L	| ID | 实验 | 开始日期 | 链接 |	| ID | Experiment | Started | Link |
L	| ID | 实验 | 状态 | 结果 | 完成日期 | 链接 |	| ID | Experiment | Status | Result | Completed | Link |
L	| ID | 实验 | 状态 | 关联 plan | 关联 iteration | 关键 commits | 配置 | 创建日期 | 完成日期 | 结果 | 链接 |	| ID | Experiment | Status | Plan | Iteration | Key commits | Configs | Created | Completed | Result | Link |
L	| 项 | 值 |	| Item | Value |
L	| 主题 | 标签 | 一句话结论 | 来源 | 日期 | 链接 |	| Topic | Tags | Takeaway | Source | Date | Link |
L	| 模块 | 用途 | 入口 | 注册日期 |	| Module | Purpose | Entry | Registered |
L	| 名称 | 说明 | 来源 | 链接 |	| Dataset | Description | Source | Link |
L	| Name | Description | Source | Link |	| Dataset | Description | Source | Link |
L	| 工具 | 用途 | 何时使用 | 用法 | 链接 |	| Tool | Purpose | When to use | Usage | Link |
L	| 条目 | 说明 | 链接 |	| Item | Description | Link |
L	| 轮次 | 参数 / 配置 | 结果 | 运行目录 |	| Round | Params / config | Result | Run dir |
L	| Round | Parameters / configs | Result | Run dir |	| Round | Params / config | Result | Run dir |
L	<!-- 指标 / 结论; 关闭 iteration 前必填 -->	<!-- metrics / conclusion; required before closing the iteration -->
L	<!-- 一句话结论; 关闭 exp 前必填 -->	<!-- one-line conclusion; required before closing the exp -->
P	<!-- 会话续接块:	<!-- session-resume block:
P	<!-- 完成时填写: 一句话结论	<!-- Fill in when done: one-line conclusion
P	<!-- 方向: 这个基准锚定什么方向	<!-- Direction: what direction this baseline anchors
P	> 创建:	> Created:
P	> 宿主起始 commit:	> host start commit:
P	> 宿主结束 commit:	> host end commit:
P	> 标签:	> Tags:
P	> 来源:	> Source:
P	> 示例:	> Example:
C	完成	done
C	已完成	done
C	失败	failed
C	放弃	abandoned
C	被取代	superseded
C	废弃	retired
C	生效	active
C	待审核	pending review
L	> 本文件是入口视图, 由 scripts/ 维护(new-plan.sh / complete-plan.sh / new-base-plan.sh / activate-base-plan.sh / retire-base-plan.sh), 请勿手工编辑。	> This file is an entry view maintained by scripts/ (new-plan.sh / complete-plan.sh / new-base-plan.sh / activate-base-plan.sh / retire-base-plan.sh) — do not edit it by hand.
L	> 完整历史见 [plan/index.md](plan/index.md); 单个计划内容在 plan/todo|done/ 下, 基准计划(base plan)在 plan/base/ 下, 按需读取。	> Full history: [plan/index.md](plan/index.md); individual plans live under plan/todo|done/, base plans under plan/base/ — read them on demand.
L	| ID | 计划 | 基准 | 创建日期 | 链接 |	| ID | Plan | Base | Created | Link |
L	## Done (最近 10 条)	## Done (last 10)
L	| ID | 计划 | 状态 | 结果 | 完成日期 | 链接 |	| ID | Plan | Status | Result | Completed | Link |
L	## Base 基准计划	## Base plans
L	> 方向锚点: 待审核 / 生效; 退役(被取代/废弃)只留全量索引。生效后的文件不可变 — 修改即损坏(doctor 报出)。	> Direction anchors: pending review / active; a retired plan (superseded/retired) keeps only its full-index row. Once active a file is immutable — editing it is damage (doctor reports it).
L	| ID | 方向 | 状态 | 创建日期 | 链接 |	| ID | Direction | Status | Created | Link |
L	> 本文件是入口视图, 由 scripts/ 维护(new-iteration.sh / close-iteration.sh), 请勿手工编辑。	> This file is an entry view maintained by scripts/ (new-iteration.sh / close-iteration.sh) — do not edit it by hand.
L	> 完整历史见 [iterations/index.md](iterations/index.md); 每轮详情在 iterations/iteration_NNNN/readme.md。	> Full history: [iterations/index.md](iterations/index.md); each round's details live in iterations/iteration_NNNN/readme.md.
L	> 最新一轮: [iterations/latest](iterations/latest)	> Latest round: [iterations/latest](iterations/latest)
L	## 进行中	## In progress
L	| ID | Plan | 内容 | 开始日期 | 链接 |	| ID | Plan | Summary | Started | Link |
L	## 最近完成 (10 条)	## Recently done (last 10)
L	| ID | Plan | 内容 | 结果 | 完成日期 | 链接 |	| ID | Plan | Summary | Result | Completed | Link |
L	> 本文件是入口视图, 由 scripts/ 维护(new-exp.sh / start-exp.sh / complete-exp.sh), 请勿手工编辑。	> This file is an entry view maintained by scripts/ (new-exp.sh / start-exp.sh / complete-exp.sh) — do not edit it by hand.
L	> 完整历史见 [exp/index.md](exp/index.md); 单个实验手册在 exp/todo|doing|done/ 下, 按需读取。	> Full history: [exp/index.md](exp/index.md); individual experiment manuals live under exp/todo|doing|done/ — read them on demand.
L	> exp 只在用户显式要求走 /agentspace-exp、或 agent 同一会话内最多提议一次并经用户确认后登记(见 AGENTS.md Modules: exp 节)。	> An exp is enrolled only when the user explicitly asks for /agentspace-exp, or when the agent proposes it at most once per session and the user confirms (see AGENTS.md Modules: exp).
L	| ID | 实验 | 创建日期 | 链接 |	| ID | Experiment | Created | Link |
L	| ID | 实验 | 开始日期 | 链接 |	| ID | Experiment | Started | Link |
L	| ID | 实验 | 状态 | 结果 | 完成日期 | 链接 |	| ID | Experiment | Status | Result | Completed | Link |
L	# Env 实验环境	# Env — experiment environment
L	> 本文件是**实验环境的唯一事实来源**, 由 agent 直接维护。	> This file is the **single source of truth for the experiment environment**, maintained by the agent directly.
L	> 环境变化(换容器 / 换 conda / 换机器 / 升级依赖)必须当天更新本文件。	> An environment change (new container / new conda env / new machine / dependency upgrade) is recorded here the same day.
L	> 测试脚本属于代码仓库(与代码一起版本化), 不在这里索引。	> Test scripts belong to code repositories (versioned with the code) and are not indexed here.
L	## 实验环境	## Experiment environment
L	| 项 | 值 |	| Item | Value |
L	| 容器/镜像 | <!-- 如 registry.xxx/team/img:tag --> |	| Container/image | <!-- e.g. registry.xxx/team/img:tag --> |
L	| conda 环境 | <!-- 如 py310-torch2.3 --> |	| conda env | <!-- e.g. py310-torch2.3 --> |
L	| GPU/机器 | <!-- 如 8xA100, 机器名/集群 --> |	| GPU/machine | <!-- e.g. 8xA100, machine name/cluster --> |
L	| 关键依赖 | <!-- 版本约束, 如 torch==2.3.0 --> |	| Key dependencies | <!-- version constraints, e.g. torch==2.3.0 --> |
L	| 其他 | <!-- 环境变量/挂载/网络等 --> |	| Other | <!-- env vars / mounts / network --> |
L	# Notes 持久知识库	# Notes — persistent knowledge base
L	> 跨 plan/iteration 可迁移的结论与踩坑记录。本索引由 agent 直接维护。	> Transferable conclusions and pitfalls across plans/iterations. The agent maintains this index directly.
L	> 写入规则: **每条笔记必须带"来源"**(plan:NNNN / iteration_NNNN), 否则不予记录。	> Write rule: **every note carries its source** (plan:NNNN / iteration_NNNN), otherwise it is not recorded.
L	> 触发时机: plan 完成产出可迁移教训时; 发现坑时立即记录。	> Trigger: when a plan completes and yields transferable lessons; record a pitfall as soon as it turns up.
L	> 笔记本体在 notes/ 下(模板 templates/note.md), 按需读取。	> Note bodies live under notes/ (template: templates/note.md) — read them on demand.
L	| 主题 | 标签 | 一句话结论 | 来源 | 日期 | 链接 |	| Topic | Tags | Takeaway | Source | Date | Link |
L	# Register 模块注册表	# Register — module registry
L	> 按需扩展模块的登记处。注册新模块前**必须先与用户确认**, 然后用 `scripts/register-module.sh <name> "用途"` 注册(迁移保留模块的登记由 /agentspace-update 自动完成)。	> Registry of on-demand extension modules. Registering a new module **needs explicit user confirmation**; use `scripts/register-module.sh <name> "purpose"` (migration-kept modules are registered automatically by /agentspace-update).
L	> 每个模块 = `<name>.md`(入口索引) + `<name>/`(内容), 模板 templates/module-entry.md。	> Every module = `<name>.md` (entry index) + `<name>/` (content); template: templates/module-entry.md.
L	> 示例: <module>.md + <module>/ 存放该模块的入口索引与内容。	> Example: <module>.md + <module>/ holds the module's entry index and content.
L	## 已注册模块	## Registered modules
L	| 模块 | 用途 | 入口 | 注册日期 |	| Module | Purpose | Entry | Registered |
L	# Iterations 全量索引	# Iterations — full index
L	> 自项目创建以来的所有 iteration, 由 scripts/ 维护, 请勿手工编辑。	> Every iteration since project creation, maintained by scripts/ — do not edit by hand.
L	> 一个 iteration 必属且仅属一个 plan。入口视图(iterations.md)截断的历史在此完整保留。	> An iteration belongs to exactly one plan. History truncated from the entry view (iterations.md) is kept here in full.
L	| ID | Plan | 内容 | 状态 | 开始日期 | 完成日期 | 结果 | 链接 |	| ID | Plan | Summary | Status | Started | Completed | Result | Link |
L	# Experiments 全量索引	# Experiments — full index
L	> 自项目创建以来的所有 exp, 由 scripts/ 维护, 请勿手工编辑。	> Every exp since project creation, maintained by scripts/ — do not edit by hand.
L	> exp 独立于 plan/iteration, 可无关联(关联列为 - 时)。入口视图(exp.md)截断的历史在此完整保留。	> An exp is independent of plans/iterations (the link columns show - when none). History truncated from the entry view (exp.md) is kept here in full.
L	> 关键 commits = 测试用仓库的 commit 点(repo@sha, 关闭时落定); 配置 = exp/exp_spec/exp_NNNN/ 内的配置文件名(关闭时快照)。	> Key commits = commit points in test repos (repo@sha, fixed at closure); Configs = config file names under exp/exp_spec/exp_NNNN/ (snapshot at closure).
L	| ID | 实验 | 状态 | 关联 plan | 关联 iteration | 关键 commits | 配置 | 创建日期 | 完成日期 | 结果 | 链接 |	| ID | Experiment | Status | Plan | Iteration | Key commits | Configs | Created | Completed | Result | Link |
L	# Handoff 索引	# Handoff index
L	> 一次性会话交接文件索引, 由 scripts/handoff.sh 维护, 请勿手工编辑。	> Index of one-shot session handoff files, maintained by scripts/handoff.sh, do not edit by hand.
L	> 生成: /agentspace-handoff-produce; 消费: /agentspace-handoff-consume。	> Produce: /agentspace-handoff-produce; consume: /agentspace-handoff-consume.
P	> 状态: 完成 (	> Status: done (
P	> 状态: 已完成 (	> Status: done (
P	> 状态: 失败 (	> Status: failed (
P	> 状态: 放弃 (	> Status: abandoned (
P	> 状态: kept(--keep,	> Status: kept (--keep,
L	> 按需扩展模块的登记处。注册新模块前**必须先与用户确认**, 然后用 `scripts/register-module.sh <name> "用途"` 注册。	> Registry of on-demand extension modules. Registering a new module **needs explicit user confirmation**; use `scripts/register-module.sh <name> "purpose"` (migration-kept modules are registered automatically by /agentspace-update).
L	> 示例: examples.md + examples/ 存放固定测试配置。	> Example: <module>.md + <module>/ holds the module's entry index and content.
L	> 示例: <module>.md + <module>/ 存放该模块的入口索引与内容。	> Example: <module>.md + <module>/ holds the module's entry index and content.
L	> 自项目创建以来的所有 plan, 由 scripts/ 维护, 请勿手工编辑。	> Every plan since project creation, maintained by scripts/ — do not edit by hand.
L	> 状态: todo / 完成 / 失败 / 放弃。入口视图(plan.md)截断的历史在此完整保留。	> Status: todo / done / failed / abandoned. History truncated from the entry view (plan.md) is kept here in full.
L	> 基准计划(base plan)单独计数(id 形如 base:NNNN), 登记在下方 Base 节; 状态: 待审核 / 生效 / 被取代 / 废弃, 校验列为激活时钉定的文件 sha256 前 12 位 — 生效后的 base plan 文件不可变, 校验不符即损坏。	> Base plans (direction anchors) are counted separately (ids look like base:NNNN) and registered in the Base section below; states: pending review / active / superseded / retired. The checksum column holds the first 12 hex digits of the file's sha256 pinned at activation — an activated base plan file is immutable, and a checksum mismatch means corruption.
L	| ID | 计划 | 状态 | 基准 | 创建日期 | 完成日期 | 结果 | 链接 |	| ID | Plan | Status | Base | Created | Completed | Result | Link |
L	| ID | 方向 | 状态 | 创建日期 | 审核日期 | 校验 | 备注 | 链接 |	| ID | Direction | Status | Created | Reviewed | Checksum | Notes | Link |
L	# Plans 全量索引	# Plans full index
L	# Data 公用数据	# Data shared datasets
L	> 本文件是 data/ 的入口, 记录项目中可复用的公用数据(按需模块: 由 `scripts/optional-module.sh enable data` 创建)。	> This file is the entry of data/, recording the project's reusable shared data (on-demand module: created by `scripts/optional-module.sh enable data`).
L	> data/ 存放训练集、模型权重、预处理数据等; 也可以是对其他位置的软连接。	> data/ holds training sets, model weights, preprocessed data and the like; an entry may also be a symlink to another location.
L	> data/ 全部不入 git(已 gitignore)。	> Nothing under data/ is committed (already gitignored).
L	<!-- 登记示例: | cifar10 | 10 类图像分类训练集 | 下载自官网 / 软连接到 /data/shared | [软连接](data/cifar10) | -->	<!-- example row: | cifar10 | 10-class image classification training set | downloaded from the official site / symlinked to /data/shared | [symlink](data/cifar10) | -->
L	# Utils 复用工具	# Utils reusable tools
L	> 频繁使用的辅助工具(做图 / 机器状态查询 / 运行状态查询 / 日志分析等); 按需模块: 由 `scripts/optional-module.sh enable utils` 创建。	> Frequently used helper tools (plotting / machine state queries / run state queries / log analysis …); on-demand module: created by `scripts/optional-module.sh enable utils`.
L	> 原则: **复用而非重写** — 需要工具时先查本表; 新工具写完后登记。	> Principle: **reuse, do not rewrite** — look this table up first when you need a tool; register a new one once it is written.
L	> 本索引由 agent 直接维护; 脚本本体在 utils/ 下。	> The agent maintains this index directly; the scripts themselves live under utils/.
L	<!-- 登记示例: | plot-loss | 画训练曲线 | 迭代关闭后出图 | python utils/plot-loss.py data/loss.log | [utils/plot-loss.py](utils/plot-loss.py) | -->	<!-- example row: | plot-loss | plots the training curve | after an iteration closes | python utils/plot-loss.py data/loss.log | [utils/plot-loss.py](utils/plot-loss.py) | -->
H	当前状态 · 下步	Current state · next steps
H	当前状态·下一步	Current state · next steps
H	当前状态·下步	Current state · next steps
L	<!-- 这个计划要达成什么(一句话、可验证的终点) -->	<!-- What this plan must achieve (one sentence, a verifiable end point) -->
L	<!-- 为什么做; 相关上下文 / 参考文献 / 链接 -->	<!-- Why do it; context / references / links -->
L	<!-- 本计划预计触动的仓库与文件/语义面 — 并行适用性判定的输入(多 plan 并行时据此判断改动面是否与其他进行中 plan 相交):	<!-- Repos and files/semantic surface this plan is expected to touch — the input for the parallel-applicability decision (with several plans in flight, use it to decide whether this change surface intersects another in-progress plan):
L	     逐仓库一行, <仓库路径>: 预计改动的文件/目录/接口面; 计划演进时同步更新。	     one line per repo, <repo path>: files/dirs/interfaces expected to change; keep it current as the plan evolves.
L	     不并行也用一句话写清(如 "仅台账, 不动代码仓库"); 留空时先补写再开始并行。 -->	     Even without parallelism, say it in one sentence (e.g. "ledger only, no code repo touched"); if left blank, fill it in before starting parallel work. -->
L	<!-- agent 填写: 拆解为可勾选的步骤 -->	<!-- agent fills in: break down into checkable steps -->
L	<!-- 由 new-iteration.sh 自动追加, 请勿手工编辑 -->	<!-- appended automatically by new-iteration.sh, do not edit by hand -->
L	<!-- 完成时填写: 一句话结论 + 关键证据(iteration 引用 / 文件链接)。	<!-- Fill in when done: one-line conclusion + key evidence (iteration reference / file link).
L	     有可迁移教训时, 同步记录 notes/ -->	     When a lesson transfers, record it under notes/ too -->
L	<!-- 会话续接块: 每次结束工作前更新"干到哪 / 卡在哪 / 下一步做什么"。	<!-- session-resume block: before ending every work session update "how far it got / where it is stuck / what comes next".
L	     这是新会话恢复上下文的入口; iteration 关闭后本节冻结。 -->	     This is the entry point for a new session to recover context; the section freezes once the iteration closes. -->
L	<!-- 这一轮代码/状态变更要完成什么(实现某功能的中间步骤, 可能伴随实验验证) -->	<!-- What this round of code/state change must accomplish (an intermediate step toward a feature, possibly with experiment verification) -->
L	<!-- 本轮相对上一轮改了什么(代码 / 配置 / 数据 / 环境)。	<!-- What changed relative to the previous round (code / config / data / environment).
L	     有关键代码变更时, 保存宿主仓库 diff 到 data/:	     For a key code change, save the host repo diff into data/:
L	     git -C <宿主> diff <起始commit>..<结束commit> > data/diff-<起始>..<结束>.patch	     git -C <host> diff <start commit>..<end commit> > data/diff-<start>..<end>.patch
L	     并在下方登记 diff 文件。	     and register the diff file below.
L	     同时列出本轮涉及的文件路径(每行一个), 便于日后检索:	     Also list the file paths this round touched (one per line) for later retrieval:
L	     - 文件: path/to/file.py	     - file: path/to/file.py
L	     - 文件: path/to/other.cfg -->	     - file: path/to/other.cfg -->
L	<!-- 由 new-exp.sh 自动追加(关联本 iteration 的 exp), 请勿手工编辑 -->	<!-- appended automatically by new-exp.sh (the exps linked to this iteration), do not edit by hand -->
L	<!-- 引用 env.md 的环境条目。	<!-- Reference the environment rows in env.md.
L	     宿主起始/结束 commit 由脚本自动记录(创建时/关闭时各一行)。	     The host start/end commits are recorded by the scripts automatically (one line at creation, one at close).
L	     宿主有未提交改动时, 把 diff 存到 data/: git -C <宿主> diff > data/code.diff	     When the host has uncommitted changes, save the diff into data/: git -C <host> diff > data/code.diff
L	     并行轮次在本节登记 PR 簿记永久锚点:	     Parallel rounds register their permanent PR-bookkeeping anchors in this section:
L	     每仓库一行 <repo> <worktree 分支>:<base-sha>(创建 worktree 时的主线基点, 主线永远可达)。 -->	     one line per repo, <repo> <worktree branch>:<base-sha> (the mainline base point when the worktree was created; mainline stays reachable forever). -->
L	<!-- 每次运行一行: 参数 / 配置 / 结果 / 运行目录。同类运行共用一张表, 需要时按分组追加。	<!-- One line per run: params / config / result / run dir. Runs of the same kind share one table; append grouped tables as needed.
L	     产物放 iteration_NNNN/data/runs/r<N>/(一次运行一个目录, 输入与产出在一起);	     Artifacts go under iteration_NNNN/data/runs/r<N>/ (one directory per run, inputs and outputs together);
L	     目录名固定为 r1、r2 …, 与 readme 的行一一对应。 -->	     directory names are fixed as r1, r2 …, matching the readme rows one to one. -->
L	<!-- 指标 / 结论; 关闭 iteration 前必填 -->	<!-- metrics / conclusion; required before closing the iteration -->
L	<!-- 并行轮次追加: 验证档位与理由在执行前写定于本节;	<!-- Parallel rounds append here: the verification tier and its rationale are written down in this section before execution;
L	     合并后登记每仓库 squash SHA(永久锚点), 空净差合并记 no-op。 -->	     after merging, register each repo's squash SHA (permanent anchor); an empty-net-diff merge is recorded as no-op. -->
L	<!-- data/ 下各文件是什么、怎么产生的(实验产物 + 代码 diff)。	<!-- What each file under data/ is and how it was produced (experiment artifacts + code diff).
L	     data/ 全量本地保存, 已被 gitignore 屏蔽, 不入 git -->	     data/ is kept locally in full, shielded by gitignore, never committed -->
L	<!-- append-only: 每次工作追加一行, 不修改历史行。	<!-- append-only: append one line per work session, never modify historical lines.
L	     并行轮次的临时锚点(worktree 分支 HEAD / 吸收主线后的基点)记本节, 合并清理后即失效。 -->	     Parallel rounds' temporary anchors (worktree branch HEAD / the base point after absorbing mainline) are recorded here and expire once the merge is cleaned up. -->
L	<!-- 要回答的问题(一句话) + 固定的测试范围(数据/模型/环境边界); 明确写出范围外的内容。	<!-- The question to answer (one sentence) + the fixed test scope (data/model/environment boundaries); state explicitly what is out of scope.
L	     一个 exp = 一个大目标下的一组实验轮次: 本节写目标级的问题与范围, 各轮细节留在"轮次"节。	     One exp = a group of experiment rounds under one big goal: this section holds the goal-level question and scope; per-round detail stays in the "Rounds" section.
L	     范围未固定前不开跑(agentspace-better-exp 对齐输出落本节)。 -->	     Do not start running before the scope is fixed (the agentspace-better-exp alignment output lands in this section). -->
L	<!-- 目标级预期结果 + 成功判据 + 证伪判据(开跑前写定); 终止条件与预算(时长/成本上限)。 -->	<!-- Goal-level expected result + success criteria + falsification criteria (written before the first run); stop conditions and budget (time/cost ceiling). -->
L	<!-- 目标级方法概述: 基线与对照(公平性: 同数据/同环境/同口径, 单变量) / 迭代数与 warmup /	<!-- Goal-level method summary: baseline and control (fairness: same data / same environment / same protocol, single variable) / number of iterations and warmup /
L	     计时口径(只计核心目标, 无外部开销) / 随机种子与方差报告 / 指标定义(公式/单位/统计口径) /	     timing protocol (only the core goal, no external overhead) / random seeds and variance reporting / metric definitions (formula/unit/statistical protocol) /
L	     复现命令。配置文件写入 exp/exp_spec/exp_{{ID}}/ 并逐个登记(文件名 + 一句话说明;	     reproduction commands. Config files go into exp/exp_spec/exp_{{ID}}/ and are registered one by one (file name + one-sentence description;
L	     多轮实验建议按轮命名, 如 run1-baseline.yaml、run2-lr-sweep.yaml)。 -->	     name them per round when there are several, e.g. run1-baseline.yaml, run2-lr-sweep.yaml). -->
L	<!-- 一个 exp = 一个大目标: 后续小轮次(新参数轮/补测/增量结果)追加在本节, 不新开 exp、	<!-- One exp = one big goal: later small rounds (new parameter round / re-measurement / incremental result) append to this section without opening a new exp,
L	     无需再过登记确认(agent 报备即可); 归属不清(后续轮次还是新目标)问用户。	     and need no second enrollment confirmation (telling the agent is enough); when the attribution is unclear (follow-up round or new goal), ask the user.
L	     每轮一个三级标题, 按时间追加, 不改历史轮次:	     One level-3 heading per round, appended in time order, historical rounds never modified:
L	       ### run-1 ({{DATE}}) — 一句话本轮问题	       ### run-1 ({{DATE}}) — one sentence for this round's question
L	       - 变更: 相对上一轮改了什么(单变量); 首轮写主要设置	       - change: what changed relative to the previous round (single variable); the first round states the main settings
L	       - 配置: 本轮配置文件名(exp/exp_spec/exp_{{ID}}/ 内)	       - config: this round's config file name (inside exp/exp_spec/exp_{{ID}}/)
L	       - 结果: 一句话本轮结论	       - result: one sentence for this round's conclusion
L	       - 数据: exp/exp_data/exp_{{ID}}/ 下本轮产物(建议按轮建子目录 run1/)	       - data: this round's artifacts under exp/exp_data/exp_{{ID}}/ (a per-round subdirectory run1/ is recommended)
L	     目标级五轴设计对齐只在登记时做一次; 后续轮次做增量核对(改了什么、是否仍单变量)。 -->	     The goal-level five-axis design alignment is done once at enrollment; later rounds do an incremental check (what changed, still single-variable). -->
L	<!-- 关联 plan / iteration(可无); 测试用的关键仓库 commit 点在关闭时经 --commit 落索引。 -->	<!-- Linked plan / iteration (optional); the key repo commit points used for the test land in the index at close via --commit. -->
L	<!-- 一句话结论; 关闭 exp 前必填 -->	<!-- one-line conclusion; required before closing the exp -->
L	<!-- exp_data/exp_{{ID}}/ 下各文件是什么、怎么产生的(多轮按轮说明)。	<!-- What each file under exp_data/exp_{{ID}}/ is and how it was produced (per round when there are several).
L	     exp_data 为本机全量记录(不入 git), 关联 iteration 的 data/ 产物复制一份至此;	     exp_data is the local-only full record (never committed); copy the linked iteration's data/ artifacts here;
L	     持久结论走本节与 notes, 不依赖 exp_data 的可迁移性。 -->	     durable conclusions go into this section and into notes, never relying on exp_data's transferability. -->
L	<!-- append-only: 每次工作追加一行, 不修改历史行。 -->	<!-- append-only: append one line per work session, never modify historical lines. -->
L	<!-- 项目一句话 + 实验环境 + 关键仓库/入口(从 AGENTS.md / env.md 提炼) -->	<!-- One sentence on the project + experiment environment + key repos/entries (distilled from AGENTS.md / env.md) -->
L	<!-- 进行中 plan/iteration + latest readme 续接块 + 最近关闭(status.sh 快照) -->	<!-- In-progress plan/iteration + the latest readme's session-resume block + the most recent close (status.sh snapshot) -->
L	<!-- 做了什么 / 关键决定 / 数据产物(data/ 路径) -->	<!-- What was done / key decisions / data artifacts (data/ paths) -->
L	<!-- 新 agent 的直接任务清单 -->	<!-- The new agent's direct task list -->
L	<!-- 未决决策 / 风险 / 需要用户拍板的事 -->	<!-- Undecided decisions / risks / things needing the user's call -->
L	<!-- plan:NNNN / iteration_NNNN / notes / 关键文件路径 -->	<!-- plan:NNNN / iteration_NNNN / notes / key file paths -->
L	> 标签: <!-- 可选: 主题词, 如 训练/torch/数据预处理, 便于检索聚合 -->	> Tags: <!-- optional: topic words, e.g. training/torch/data-preprocessing, for retrieval and grouping -->
L	> 来源: <!-- 必填: plan:NNNN / iteration_NNNN 等证据引用 -->	> Source: <!-- required: plan:NNNN / iteration_NNNN or another evidence reference -->
L	<!-- 可迁移的一句话结论 -->	<!-- The one-sentence conclusion worth transferring -->
L	<!-- 上下文 / 数据 / 复现方式 -->	<!-- Context / data / how to reproduce -->
L	<!-- 由 iteration 提炼的笔记必须在此回链该 iteration 的 readme (doctor [8] 审计该回链) -->	<!-- A note distilled from an iteration must back-link that iteration's readme here (doctor [8] audits that back-link) -->
L	<!-- 方向: 这个基准锚定什么方向(一段话, 描述"去哪", 不描述"怎么做") -->	<!-- Direction: what direction this baseline anchors (one paragraph describing "where to", not "how") -->
L	<!-- 由本基准派生的一切任务(plan/iteration/exp)必须遵守的最基础约束; 逐条列出, 可验证 -->	<!-- The most fundamental constraints every task derived from this baseline (plan/iteration/exp) must obey; list them one by one, verifiable -->
L	<!-- 明确不做什么; 超出本基准范围的改动不受其约束 -->	<!-- What is explicitly NOT done; changes beyond this baseline's scope are not bound by it -->
L	<!-- 用户直接在本文件上以评论/批注形式反馈审核意见;	<!-- The user gives review feedback directly in this file as comments/annotations;
L	     待审核期间 agent 可按用户评论修订本文件(每次修订后同样呈交, 直至用户批准);	     while pending review the agent may revise this file per the user's comments (present every revision the same way until the user approves);
L	     激活(activate-base-plan.sh)后本文件永久冻结 — 任何后续修改都视为损坏(doctor [17] 依据激活时校验和报出)。	     after activation (activate-base-plan.sh) this file is frozen for good — any later modification counts as corruption (doctor [17] reports it against the activation checksum).
L	     若本基准被证明不可实现或存在正确性错误, 必须显式告知用户, 由用户决定方向变更(新基准取代或废弃, 本文件永不改写)。 -->	     If this baseline proves unimplementable or wrong, tell the user explicitly; the user decides the direction change (a new baseline supersedes or voids it, this file is never rewritten). -->
L	> 索引: 见 plan.md 与 plan/index.md (由 scripts/ 维护)	> Index: see plan.md and plan/index.md (maintained by scripts/)
L	> 索引: 见 exp.md 与 exp/index.md (由 scripts/ 维护)	> Index: see exp.md and exp/index.md (maintained by scripts/)
L	<!-- 这个计划要达成什么(一句话、可验证的终点) -->	<!-- What this plan must achieve (one sentence, a verifiable end point) -->
L	<!-- 为什么做; 相关上下文 / 参考文献 / 链接 -->	<!-- Why do it; context / references / links -->
L	<!-- 本计划预计触动的仓库与文件/语义面 — 并行适用性判定的输入(见 agentspace-parallel skill §2):	<!-- Repos and files/semantic surface this plan is expected to touch — the input for the parallel-applicability decision (with several plans in flight, use it to decide whether this change surface intersects another in-progress plan):
L	     逐仓库一行, <仓库路径>: 预计改动的文件/目录/接口面; 计划演进时同步更新。	     one line per repo, <repo path>: files/dirs/interfaces expected to change; keep it current as the plan evolves.
L	     不并行也用一句话写清(如 "仅台账, 不动代码仓库"); 留空时并行检查会要求先补写。 -->	     Even without parallelism, say it in one sentence (e.g. "ledger only, no code repo touched"); if left blank, fill it in before starting parallel work. -->
L	<!-- agent 填写: 拆解为可勾选的步骤 -->	<!-- agent fills in: break down into checkable steps -->
L	<!-- 由 new-iteration.sh 自动追加, 请勿手工编辑 -->	<!-- appended automatically by new-iteration.sh, do not edit by hand -->
L	<!-- 完成时填写: 一句话结论 + 关键证据(iteration 引用 / 文件链接)。	<!-- Fill in when done: one-line conclusion + key evidence (iteration reference / file link).
L	     有可迁移教训时, 同步记录 notes/ -->	     When a lesson transfers, record it under notes/ too -->
L	<!-- 会话续接块: 每次结束工作前更新"干到哪 / 卡在哪 / 下一步做什么"。	<!-- session-resume block: before ending every work session update "how far it got / where it is stuck / what comes next".
L	     这是新会话恢复上下文的入口; iteration 关闭后本节冻结。 -->	     This is the entry point for a new session to recover context; the section freezes once the iteration closes. -->
L	<!-- 这一轮代码/状态变更要完成什么(实现某功能的中间步骤, 可能伴随实验验证) -->	<!-- What this round of code/state change must accomplish (an intermediate step toward a feature, possibly with experiment verification) -->
L	<!-- 本轮相对上一轮改了什么(代码 / 配置 / 数据 / 环境)。	<!-- What changed relative to the previous round (code / config / data / environment).
L	     有关键代码变更时, 保存宿主仓库 diff 到 data/:	     For a key code change, save the host repo diff into data/:
L	     git -C <宿主> diff <起始commit>..<结束commit> > data/diff-<起始>..<结束>.patch	     git -C <host> diff <start commit>..<end commit> > data/diff-<start>..<end>.patch
L	     并在下方登记 diff 文件。	     and register the diff file below.
L	     同时列出本轮涉及的文件路径(每行一个), 便于日后检索:	     Also list the file paths this round touched (one per line) for later retrieval:
L	     - 文件: path/to/file.py	     - file: path/to/file.py
L	     - 文件: path/to/other.cfg -->	     - file: path/to/other.cfg -->
L	<!-- 由 new-exp.sh 自动追加(关联本 iteration 的 exp), 请勿手工编辑 -->	<!-- appended automatically by new-exp.sh (the exps linked to this iteration), do not edit by hand -->
L	<!-- 引用 tests.md 的环境条目。	<!-- Reference the environment rows in env.md.
L	     宿主起始/结束 commit 由脚本自动记录(创建时/关闭时各一行)。	     The host start/end commits are recorded by the scripts automatically (one line at creation, one at close).
L	     宿主有未提交改动时, 把 diff 存到 data/: git -C <宿主> diff > data/code.diff	     When the host has uncommitted changes, save the diff into data/: git -C <host> diff > data/code.diff
L	     并行轮次(agentspace-parallel)在本节登记 PR 簿记永久锚点:	     Parallel rounds register their permanent PR-bookkeeping anchors in this section:
L	     每仓库一行 <repo> plan-<id>:<base-sha>(创建泳道时的主线基点, 主线永远可达)。 -->	     one line per repo, <repo> <worktree branch>:<base-sha> (the mainline base point when the worktree was created; mainline stays reachable forever). -->
L	<!-- 指标 / 结论; 关闭 iteration 前必填 -->	<!-- metrics / conclusion; required before closing the iteration -->
L	<!-- 并行轮次追加: 验收层级(T0-T3)与理由在执行前写定于本节;	<!-- Parallel rounds append here: the verification tier and its rationale are written down in this section before execution;
L	     合并后登记每仓库 squash SHA(永久锚点), 空净差合并记 no-op。 -->	     after merging, register each repo's squash SHA (permanent anchor); an empty-net-diff merge is recorded as no-op. -->
L	<!-- data/ 下各文件是什么、怎么产生的(实验产物 + 代码 diff)。	<!-- What each file under data/ is and how it was produced (experiment artifacts + code diff).
L	     data/ 全量本地保存, 已被 gitignore 屏蔽, 不入 git -->	     data/ is kept locally in full, shielded by gitignore, never committed -->
L	<!-- append-only: 每次工作追加一行, 不修改历史行。	<!-- append-only: append one line per work session, never modify historical lines.
L	     并行轮次的临时锚点(泳道分支 HEAD / absorb 基点)记本节, 合并清理后即失效。 -->	     Parallel rounds' temporary anchors (worktree branch HEAD / the base point after absorbing mainline) are recorded here and expire once the merge is cleaned up. -->
L	<!-- 要回答的问题(一句话) + 固定的测试范围(数据/模型/环境边界); 明确写出范围外的内容。	<!-- The question to answer (one sentence) + the fixed test scope (data/model/environment boundaries); state explicitly what is out of scope.
L	     一个 exp = 一个大目标下的一组实验轮次: 本节写目标级的问题与范围, 各轮细节留在"轮次"节。	     One exp = a group of experiment rounds under one big goal: this section holds the goal-level question and scope; per-round detail stays in the "Rounds" section.
L	     范围未固定前不开跑(agentspace-better-exp 对齐输出落本节)。 -->	     Do not start running before the scope is fixed (the agentspace-better-exp alignment output lands in this section). -->
L	<!-- 目标级预期结果 + 成功判据 + 证伪判据(开跑前写定); 终止条件与预算(时长/成本上限)。 -->	<!-- Goal-level expected result + success criteria + falsification criteria (written before the first run); stop conditions and budget (time/cost ceiling). -->
L	<!-- 目标级方法概述: 基线与对照(公平性: 同数据/同环境/同口径, 单变量) / 迭代数与 warmup /	<!-- Goal-level method summary: baseline and control (fairness: same data / same environment / same protocol, single variable) / number of iterations and warmup /
L	     计时口径(只计核心目标, 无外部开销) / 随机种子与方差报告 / 指标定义(公式/单位/统计口径) /	     timing protocol (only the core goal, no external overhead) / random seeds and variance reporting / metric definitions (formula/unit/statistical protocol) /
L	     复现命令。配置文件写入 examples/exp_spec/exp_{{ID}}/ 并逐个登记(文件名 + 一句话说明;	     reproduction commands. Config files go into exp/exp_spec/exp_{{ID}}/ and are registered one by one (file name + one-sentence description;
L	     多轮实验建议按轮命名, 如 run1-baseline.yaml、run2-lr-sweep.yaml)。 -->	     name them per round when there are several, e.g. run1-baseline.yaml, run2-lr-sweep.yaml). -->
L	<!-- 一个 exp = 一个大目标: 后续小轮次(新参数轮/补测/增量结果)追加在本节, 不新开 exp、	<!-- One exp = one big goal: later small rounds (new parameter round / re-measurement / incremental result) append to this section without opening a new exp,
L	     无需再过登记确认(agent 报备即可); 归属不清(后续轮次还是新目标)问用户。	     and need no second enrollment confirmation (telling the agent is enough); when the attribution is unclear (follow-up round or new goal), ask the user.
L	     每轮一个三级标题, 按时间追加, 不改历史轮次:	     One level-3 heading per round, appended in time order, historical rounds never modified:
L	       ### run-1 ({{DATE}}) — 一句话本轮问题	       ### run-1 ({{DATE}}) — one sentence for this round's question
L	       - 变更: 相对上一轮改了什么(单变量); 首轮写主要设置	       - change: what changed relative to the previous round (single variable); the first round states the main settings
L	       - 配置: 本轮配置文件名(examples/exp_spec/exp_{{ID}}/ 内)	       - config: this round's config file name (inside exp/exp_spec/exp_{{ID}}/)
L	       - 结果: 一句话本轮结论	       - result: one sentence for this round's conclusion
L	       - 数据: exp/exp_data/exp_{{ID}}/ 下本轮产物(建议按轮建子目录 run1/)	       - data: this round's artifacts under exp/exp_data/exp_{{ID}}/ (a per-round subdirectory run1/ is recommended)
L	     目标级五轴设计对齐只在登记时做一次; 后续轮次做增量核对(改了什么、是否仍单变量)。 -->	     The goal-level five-axis design alignment is done once at enrollment; later rounds do an incremental check (what changed, still single-variable). -->
L	<!-- 关联 plan / iteration(可无); 测试用的关键仓库 commit 点在关闭时经 --commit 落索引。 -->	<!-- Linked plan / iteration (optional); the key repo commit points used for the test land in the index at close via --commit. -->
L	<!-- 一句话结论; 关闭 exp 前必填 -->	<!-- one-line conclusion; required before closing the exp -->
L	<!-- exp_data/exp_{{ID}}/ 下各文件是什么、怎么产生的(多轮按轮说明)。	<!-- What each file under exp_data/exp_{{ID}}/ is and how it was produced (per round when there are several).
L	     exp_data 为本机全量记录(不入 git), 关联 iteration 的 data/ 产物复制一份至此;	     exp_data is the local-only full record (never committed); copy the linked iteration's data/ artifacts here;
L	     持久结论走本节与 notes, 不依赖 exp_data 的可迁移性。 -->	     durable conclusions go into this section and into notes, never relying on exp_data's transferability. -->
L	<!-- append-only: 每次工作追加一行, 不修改历史行。 -->	<!-- append-only: append one line per work session, never modify historical lines. -->
L	<!-- 项目一句话 + 实验环境 + 关键仓库/入口(从 AGENTS.md / tests.md 提炼) -->	<!-- One sentence on the project + experiment environment + key repos/entries (distilled from AGENTS.md / env.md) -->
L	<!-- 进行中 plan/iteration + latest readme 续接块 + 最近关闭(status.sh 快照) -->	<!-- In-progress plan/iteration + the latest readme's session-resume block + the most recent close (status.sh snapshot) -->
L	<!-- 做了什么 / 关键决定 / 数据产物(data/ 路径) -->	<!-- What was done / key decisions / data artifacts (data/ paths) -->
L	<!-- 新 agent 的直接任务清单 -->	<!-- The new agent's direct task list -->
L	<!-- 未决决策 / 风险 / 需要用户拍板的事 -->	<!-- Undecided decisions / risks / things needing the user's call -->
L	<!-- plan:NNNN / iteration_NNNN / notes / 关键文件路径 -->	<!-- plan:NNNN / iteration_NNNN / notes / key file paths -->
L	> 标签: <!-- 可选: 主题词, 如 训练/torch/数据预处理, 便于检索聚合 -->	> Tags: <!-- optional: topic words, e.g. training/torch/data-preprocessing, for retrieval and grouping -->
L	> 来源: <!-- 必填: plan:NNNN / iteration_NNNN 等证据引用 -->	> Source: <!-- required: plan:NNNN / iteration_NNNN or another evidence reference -->
L	<!-- 可迁移的一句话结论 -->	<!-- The one-sentence conclusion worth transferring -->
L	<!-- 上下文 / 数据 / 复现方式 -->	<!-- Context / data / how to reproduce -->
L	<!-- 由 iteration 提炼的笔记必须在此回链该 iteration 的 readme (doctor [8] 审计该回链) -->	<!-- A note distilled from an iteration must back-link that iteration's readme here (doctor [8] audits that back-link) -->
L	<!-- 方向: 这个基准锚定什么方向(一段话, 描述"去哪", 不描述"怎么做") -->	<!-- Direction: what direction this baseline anchors (one paragraph describing "where to", not "how") -->
L	<!-- 由本基准派生的一切任务(plan/iteration/exp)必须遵守的最基础约束; 逐条列出, 可验证 -->	<!-- The most fundamental constraints every task derived from this baseline (plan/iteration/exp) must obey; list them one by one, verifiable -->
L	<!-- 明确不做什么; 超出本基准范围的改动不受其约束 -->	<!-- What is explicitly NOT done; changes beyond this baseline's scope are not bound by it -->
L	<!-- 用户直接在本文件上以评论/批注形式反馈审核意见;	<!-- The user gives review feedback directly in this file as comments/annotations;
L	     待审核期间 agent 可按用户评论修订本文件(每次修订后同样呈交, 直至用户批准);	     while pending review the agent may revise this file per the user's comments (present every revision the same way until the user approves);
L	     激活(activate-base-plan.sh)后本文件永久冻结 — 任何后续修改都视为损坏(doctor [17] 依据激活时校验和报出)。	     after activation (activate-base-plan.sh) this file is frozen for good — any later modification counts as corruption (doctor [17] reports it against the activation checksum).
L	     若本基准被证明不可实现或存在正确性错误, 必须显式告知用户, 由用户决定方向变更(新基准取代或废弃, 本文件永不改写)。 -->	     If this baseline proves unimplementable or wrong, tell the user explicitly; the user decides the direction change (a new baseline supersedes or voids it, this file is never rewritten). -->
L	<!-- 本计划预计触动的仓库与文件/语义面 — 并行适用性判定的输入(多 plan 并行时据此判断改动面是否与其他进行中 plan 相交):	<!-- Repos and files/semantic surface this plan is expected to touch — the input for the parallel-applicability decision (with several plans in flight, use it to decide whether this change surface intersects another in-progress plan):
L	     不并行也用一句话写清(如 "仅台账, 不动代码仓库"); 留空时先补写再开始并行。 -->	     Even without parallelism, say it in one sentence (e.g. "ledger only, no code repo touched"); if left blank, fill it in before starting parallel work. -->
L	<!-- 引用 env.md 的环境条目。	<!-- Reference the environment rows in env.md.
L	     并行轮次在本节登记 PR 簿记永久锚点:	     Parallel rounds register their permanent PR-bookkeeping anchors in this section:
L	     每仓库一行 <repo> <worktree 分支>:<base-sha>(创建 worktree 时的主线基点, 主线永远可达)。 -->	     one line per repo, <repo> <worktree branch>:<base-sha> (the mainline base point when the worktree was created; mainline stays reachable forever). -->
L	<!-- 每次运行一行: 参数 / 配置 / 结果 / 运行目录。同类运行共用一张表, 需要时按分组追加。	<!-- One line per run: params / config / result / run dir. Runs of the same kind share one table; append grouped tables as needed.
L	     产物放 iteration_NNNN/data/runs/r<N>/(一次运行一个目录, 输入与产出在一起);	     Artifacts go under iteration_NNNN/data/runs/r<N>/ (one directory per run, inputs and outputs together);
L	     目录名固定为 r1、r2 …, 与 readme 的行一一对应。 -->	     directory names are fixed as r1, r2 …, matching the readme rows one to one. -->
L	<!-- 并行轮次追加: 验证档位与理由在执行前写定于本节;	<!-- Parallel rounds append here: the verification tier and its rationale are written down in this section before execution;
L	     并行轮次的临时锚点(worktree 分支 HEAD / 吸收主线后的基点)记本节, 合并清理后即失效。 -->	     Parallel rounds' temporary anchors (worktree branch HEAD / the base point after absorbing mainline) are recorded here and expire once the merge is cleaned up. -->
L	     复现命令。配置文件写入 exp/exp_spec/exp_{{ID}}/ 并逐个登记(文件名 + 一句话说明;	     reproduction commands. Config files go into exp/exp_spec/exp_{{ID}}/ and are registered one by one (file name + one-sentence description;
L	       - 配置: 本轮配置文件名(exp/exp_spec/exp_{{ID}}/ 内)	       - config: this round's config file name (inside exp/exp_spec/exp_{{ID}}/)
L	<!-- 项目一句话 + 实验环境 + 关键仓库/入口(从 AGENTS.md / env.md 提炼) -->	<!-- One sentence on the project + experiment environment + key repos/entries (distilled from AGENTS.md / env.md) -->
AS_SCHEMA_MAP
  files="$(git -C "$WS" ls-files --cached --others --exclude-standard -- '*.md' 2>/dev/null || true)"
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    case "$rel" in scripts/*|templates/*|plan/base/*) continue ;; esac
    f="$WS/$rel"
    [ -f "$f" ] || continue
    # never write through a symlink: replace's rule, same reason (the link
    # itself would be destroyed and an external file rewritten)
    if [ -L "$f" ]; then printf 'skipped symlink %s\n' "$rel"; continue; fi
    if ul_is_binary "$f"; then continue; fi
    tmp="/dev/null"; cnt="$tdir/as-count.$$"
    if [ "$DRY" -eq 0 ]; then tmp="$(mktemp "$tdir/tmp.XXXXXXXX")" || as_die "rename-schema: mktemp failed"; fi
    n=0
    MAPFILE="$map" COUNTFILE="$cnt" FILE="$f" awk '
      BEGIN {
        FS = "\t"
        while ((getline m < ENVIRON["MAPFILE"]) > 0) {
          if (m == "" || substr(m, 1, 1) == "#") continue
          nf = split(m, a, "\t")
          if (nf < 3) continue
          k = a[1]; o = a[2]; nw = a[3]
          if (k == "H") { ho[++nh] = "## " o; hn[nh] = "## " nw }
          else if (k == "L") { lo[++nl] = o; ln[nl] = nw }
          else if (k == "P") { po[++np] = o; pn[np] = nw }
          else if (k == "C") { co[++nc] = o; cn[nc] = nw }
        }
        close(ENVIRON["MAPFILE"])
        # every target heading the file already has: renaming onto one would
        # duplicate the section (the old and the new spelling side by side)
        while ((getline l < ENVIRON["FILE"]) > 0) {
          if (substr(l, length(l), 1) == "\r") l = substr(l, 1, length(l) - 1)
          if (l ~ /^## /) have[l] = 1
        }
        close(ENVIRON["FILE"])
      }
      {
        line = $0; cr = ""
        if (substr(line, length(line), 1) == "\r") { cr = "\r"; line = substr(line, 1, length(line) - 1) }
        # A fenced code block or an HTML comment is user content: a heading-shaped
        # line inside one is an example, never a section to rename. Track both.
        if (line ~ /^[ \t]{0,3}(```|~~~)/) {
          fence = !fence
          print line cr
          next
        }
        if (fence) { print line cr; next }
        if (comment) {
          # exact old-template guidance lines inside the block are translated;
          # anything else stays the workspace comment text
          hit = 0
          for (i = 1; i <= nl; i++) {
            if (line == lo[i]) { line = ln[i]; hit = 1; break }
          }
          if (hit) hits++
          if (index(line, "-->") > 0) comment = 0
          print line cr
          next
        }
        if (index(line, "<!--") > 0 && index(line, "-->") == 0) {
          # the opener itself is plugin guidance: an exact old-template line
          # wins; otherwise run the prefix pass before entering the comment
          hit = 0
          for (i = 1; i <= nl; i++) {
            if (line == lo[i]) { line = ln[i]; hit = 1; break }
          }
          if (!hit) {
            for (i = 1; i <= np; i++) {
              if (index(line, po[i]) == 1) { line = pn[i] substr(line, length(po[i]) + 1); hit = 1; break }
            }
          }
          if (hit) hits++
          comment = 1; print line cr; next
        }
        changed = 0
        base = line; sub(/[ \t]+$/, "", base)
        for (i = 1; i <= nh; i++) {
          if (base == ho[i]) {
            if (hn[i] in have) { dup = hn[i] } else { line = hn[i]; changed = 1 }
            break
          }
        }
        if (dup != "") { print "skipped duplicate target heading: " dup > "/dev/stderr"; dup = "" }
        if (!changed) {
          for (i = 1; i <= nl; i++) { if (line == lo[i]) { line = ln[i]; changed = 1; break } }
        }
        if (!changed && line ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] 创建$/) {
          sub(/创建$/, "created", line); changed = 1
        }
        if (!changed) {
          for (i = 1; i <= np; i++) {
            if (index(line, po[i]) == 1) { line = pn[i] substr(line, length(po[i]) + 1); changed = 1; break }
          }
        }
        # Status cells are ledger bookkeeping only: a user table row that happens
        # to carry one of these words is content, not a schema value.
        if (!changed && line ~ /^\| *([0-9][0-9][0-9][0-9]|base:[0-9][0-9][0-9][0-9]) *\|/) {
          for (i = 1; i <= nc; i++) {
            pat = "| " co[i] " |"; rep = "| " cn[i] " "
            if (index(line, pat) > 0) {
              out = ""; rest = line
              while ((p = index(rest, pat)) > 0) {
                out = out substr(rest, 1, p - 1) rep
                rest = substr(rest, p + length(pat) - 1)
              }
              line = out rest; changed = 1
            }
          }
        }
        if (changed) { hits++ }
        print line cr
      }
      END { print hits + 0 > ENVIRON["COUNTFILE"]; exit (hits > 0 ? 0 : 1) }
    ' "$f" > "$tmp" || n=$?
    case "$n" in
      0) ;;
      1) [ "$tmp" = /dev/null ] || rm -f "$tmp"; rm -f "$cnt"; continue ;;
      *) [ "$tmp" = /dev/null ] || rm -f "$tmp"; rm -f "$cnt"; as_die "rename-schema: cannot rewrite $rel" ;;
    esac
    if [ "$n" -eq 0 ]; then
      count="$(cat "$cnt" 2>/dev/null || true)"
      total=$((total + ${count:-0}))
      if [ "$DRY" -eq 1 ]; then
        printf 'DRY-RUN renamed %s (%s line(s))\n' "$rel" "${count:-0}"
      else
        as_atomic_write "$f" "$tmp"
        printf 'renamed %s (%s line(s))\n' "$rel" "${count:-0}"
      fi
      add_changed "$rel"
    else
      rm -f "$tmp"
    fi
    rm -f "$cnt"
  done <<< "$files"
  rm -f "$map"
  if [ "$total" -eq 0 ]; then printf 'nothing\n'; fi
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

# The migration helpers below are shipped workspace scripts (installed by
# replace). The update transaction already holds the workspace lock, so each
# child runs with AS_LOCK_EXTERNAL=1 to take only its private temp dir; the
# post-run diff is added to the commit manifest.
add_changed_paths() {
  local rel
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    add_changed "$rel"
  done < <({ git -C "$WS" diff --name-only; git -C "$WS" ls-files --others --exclude-standard; } | sort -u)
}

run_workspace_migration() {
  local script="$1"
  [ -f "$WS/scripts/$script" ] || as_die "migration script missing: scripts/$script (run replace first)"
  if [ "$DRY" -eq 1 ]; then
    AS_LOCK_EXTERNAL=1 bash "$WS/scripts/$script" --dry-run
  else
    AS_LOCK_EXTERNAL=1 bash "$WS/scripts/$script"
    add_changed_paths
  fi
}

cmd_normalize_index() {
  run_workspace_migration fix-index-links.sh
  # Legacy v1 helper for misplaced rows under "## Base plans"; not shipped in v2 assets.
  if [ -f "$WS/scripts/fix-plan-index.sh" ]; then
    run_workspace_migration fix-plan-index.sh
  fi
}

cmd_notes_migrate() {
  run_workspace_migration notes-migrate.sh
}

cmd_plan_flatten() {
  run_workspace_migration plan-flatten.sh
}

cmd_refresh_note_index() {
  run_workspace_migration refresh-note-index.sh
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
  rename-schema)
    [ "${#ARGS[@]}" -eq 0 ] || usage
    ;;
  normalize-index|notes-migrate|refresh-note-index|plan-flatten)
    [ "${#ARGS[@]}" -eq 0 ] || usage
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
  rename-schema) cmd_rename_schema ;;
  normalize-index) cmd_normalize_index ;;
  notes-migrate) cmd_notes_migrate ;;
  plan-flatten) cmd_plan_flatten ;;
  refresh-note-index) cmd_refresh_note_index ;;
  prune) cmd_prune "${ARGS[0]}" ;;
  rollback) cmd_rollback "${ARGS[0]}" ;;
esac

print_changed
