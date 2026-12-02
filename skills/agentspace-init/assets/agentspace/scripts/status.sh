#!/usr/bin/env bash
# Read-only status workbench. Strict template — section headers, order and
# empty-state placeholders below are fixed (skills/agentspace-status/SKILL.md);
# the `- Project: —` line is a placeholder the command replaces with a
# subagent-synthesized project paragraph. Every other line is a mechanical
# aggregation — no file contents are printed.
# Usage: status.sh [plugin-version]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

PLUGIN_VERSION="${1#v}"

# Escape-aware cell splitting: \| cells must not shift fixed column positions.
# Content printed later restores the placeholder back to \|.
ESC="$(printf '\037')"

# UTF-8 byte classes for trunc (BSD sed has no \xHH — build them with printf).
L2="$(printf '\302-\337')"; L3="$(printf '\340-\357')"; L4="$(printf '\360-\364')"; CT="$(printf '\200-\277')"

# UTF-8-safe byte truncation (LC_ALL=C): exact byte cut via head -c (bash
# substring is character-based even under LC_ALL=C), then strip an incomplete
# trailing multibyte char (longest rules first).
trunc() {
  local s
  s="$(printf '%s' "$1" | head -c "$2")"
  s="$(printf '%s' "$s" | sed -e "s/\\([$L4][$CT][$CT]\\)\$//" \
                              -e "s/\\([$L4][$CT]\\)\$//" \
                              -e "s/\\([$L3][$CT]\\)\$//" \
                              -e "s/[$L2]\$//" -e "s/[$L3]\$//" -e "s/[$L4]\$//")"
  s="${s%"${s##*[^ ]}"}"   # trim trailing spaces
  printf '%s' "$s"
}

WS_VERSION="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$AS_ROOT/.agentspace-version.json" 2>/dev/null | head -1 || true)"
WS_VERSION="${WS_VERSION:-?}"

git_ok=0
git -C "$AS_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 && git_ok=1

# Host repo determination (same shape as close-iteration's as_host_head): AS_ROOT's parent
# being inside a git worktree makes it the host; the host root comes from toplevel (a
# nested workspace can sit deeper), and it must != AS_ROOT itself (guards against a
# misjudgment). The rule is defined once in lib.sh as_host_root; with an empty registry
# it is the fallback data source for the code-commits section.
HOST_OK=0; HOST_ROOT=""
HOST_ROOT="$(as_host_root || true)"
[ -n "$HOST_ROOT" ] && HOST_OK=1

echo "# AGENTSPACE Status $(as_today)"
echo

# --- project overview: the `- Project:` paragraph is filled by the command-side subagent; the rest is mechanical fact ---
AP="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan.md" 2>/dev/null | awk -F'|' -v sec="$SEC_TODO" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { n++ }
  END { print n+0 }
' || true)"
AI="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations.md" 2>/dev/null | awk -F'|' -v sec="$SEC_PROGRESS" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { n++ }
  END { print n+0 }
' || true)"
EXP_TODO="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/exp.md" 2>/dev/null | awk -F'|' -v sec="$SEC_TODO" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { n++ }
  END { print n+0 }
' || true)"
EXP_DOING="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/exp.md" 2>/dev/null | awk -F'|' -v sec="$SEC_EXP_DOING" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { n++ }
  END { print n+0 }
' || true)"
# Base plans: the entry view's Base section keeps only open states (pending review / active),
# counted per state — the pending count also drives a soft alert (the draft waits for the user's file comments).
BASE_ACTIVE="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan.md" 2>/dev/null | awk -F'|' -v sec="$SEC_BASE" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| base:/ {
    s=$4; gsub(/^ +| +$/, "", s)
    if (s == "active") n++
  }
  END { print n+0 }
' || true)"
BASE_DRAFT="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan.md" 2>/dev/null | awk -F'|' -v sec="$SEC_BASE" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| base:/ {
    s=$4; gsub(/^ +| +$/, "", s)
    if (s == "pending review") n++
  }
  END { print n+0 }
' || true)"
NOTES="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/notes.md" 2>/dev/null | awk -F'|' '
  # the count is table-agnostic: every `| ` row after the first separator row counts (acceptable in the soft-alert role)
  /^\|[ :|-]*-[ :|-]*\|$/ { seen=1; next }
  seen && /^\| / { n++ }
  END { print n+0 }
' || true)"
# doctor.sh always prints `== Done: N issues ==` (the regex matches that form, not a bare "Done:")
DOC="$( { bash "$AS_ROOT/scripts/doctor.sh" 2>/dev/null || true; } | sed -n 's/^==* *Done: *\([0-9]*\) issues.*/\1/p' | head -1 || true)"
DOC="${DOC:-?}"
case "$DOC" in
  0) DOC_MSG="0 issues ✓" ;;
  "?") DOC_MSG="unavailable" ;;
  *) DOC_MSG="$DOC issues ⚠" ;;
esac

echo "## Project overview"
echo "- Project: —"
echo "- State: workspace v$WS_VERSION | $AP plan / $AI iteration in progress | base $BASE_ACTIVE active / $BASE_DRAFT pending review | exp $EXP_TODO todo / $EXP_DOING doing | $NOTES notes | next: plan $(as_next_plan_id) / base $(as_next_base_id) / iteration $(as_next_iteration_id) / exp $(as_next_exp_id) | doctor $DOC_MSG"
echo

# --- key code repos: registry-driven (one line of mechanical fact per repo: branch/dirty/latest/upstream).
# An empty registry is a legitimate state (the user may decline to register) — show the empty state, no alert.
# Lane dedupe (agentspace-parallel): a registered checkout that is another repo's linked worktree
# is a plan lane, not a standalone repo — it folds into the main checkout's line (lane state is
# the ledger's business, not a repo-level fact); a lane whose main checkout is unregistered keeps
# its own line (with a suffix), otherwise the lane would vanish from status entirely.
repos_rows="$(as_repos)"
lanes=""
while IFS= read -r repo; do
  [ -n "$repo" ] && [ -d "$repo" ] || continue
  mwt="$(as_repo_main_worktree "$repo" 2>/dev/null || true)"
  [ -n "$mwt" ] && [ "$mwt" != "$repo" ] || continue
  lbr="$(git -C "$repo" symbolic-ref --short -q HEAD 2>/dev/null || true)"
  lanes="$lanes$mwt|$repo|${lbr:-—}"$'\n'
done <<< "$repos_rows"
lane_main_registered() { printf '%s\n' "$repos_rows" | grep -Fqx -- "$1" 2>/dev/null; }
is_collapsed_lane() {  # $1 = repo path: a lane whose main checkout is registered
  local lm lp lb
  while IFS='|' read -r lm lp lb; do
    [ -n "$lm" ] || continue
    if [ "$lp" = "$1" ] && lane_main_registered "$lm"; then return 0; fi
  done <<< "$lanes"
  return 1
}
is_any_lane() { printf '%s' "$lanes" | cut -d'|' -f2 | grep -Fqx -- "$1" 2>/dev/null; }
lane_note() {  # $1 = main repo path → " · lane: plan-0001@<project-relative path>, ..." or ""
  local out="" lm lp lb rel pbase
  pbase="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  while IFS='|' read -r lm lp lb; do
    [ -n "$lm" ] || continue
    [ "$lm" = "$1" ] || continue
    lane_main_registered "$lm" || continue
    rel="${lp#"$pbase"/}"
    out="$out, $lb@$rel"
  done <<< "$lanes"
  [ -n "$out" ] && printf ' · lane: %s' "${out#, }"
  return 0
}
echo "### Key code repos"
repos_found=0
while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  repos_found=1
  if is_collapsed_lane "$repo"; then continue; fi
  if [ ! -d "$repo" ]; then
    echo "- (registered path missing: $repo — see doctor [14])"
    continue
  fi
  rbr="$(git -C "$repo" symbolic-ref --short -q HEAD 2>/dev/null || git -C "$repo" rev-parse --short HEAD 2>/dev/null || true)"
  rdirty="$(git -C "$repo" status --porcelain 2>/dev/null | wc -l | tr -d ' ' || true)"
  rlast="$(git -C "$repo" log -1 --format='%h %ad %s' --date=short 2>/dev/null || true)"
  rab="$(git -C "$repo" rev-list --left-right --count @{u}...HEAD 2>/dev/null || true)"
  rab_str=""
  if [ -n "$rab" ]; then
    rab_str=" ↑$(printf '%s' "$rab" | cut -f2)/↓$(printf '%s' "$rab" | cut -f1)"
  fi
  lane_suffix=""
  if is_any_lane "$repo"; then lane_suffix=" · (lane checkout — its main checkout is unregistered)"; fi
  echo "- $(basename "$repo") ($repo) · ${rbr:-—} · dirty ${rdirty:-?} · latest: $(trunc "${rlast:-—}" 50)$rab_str$(lane_note "$repo")$lane_suffix"
done <<< "$repos_rows"
[ "$repos_found" -eq 0 ] && echo "  (no registered repos)"
echo

# --- version and environment ---
if [ "$git_ok" -eq 1 ]; then
  dirty="$(git -C "$AS_ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ' || true)"
  ab="$(git -C "$AS_ROOT" rev-list --left-right --count @{u}...HEAD 2>/dev/null || true)"
  if [ -n "$ab" ]; then
    behind="$(printf '%s' "$ab" | cut -f1)"; ahead="$(printf '%s' "$ab" | cut -f2)"
    ab_str="ahead $ahead / behind $behind"
  else
    ab_str="(no upstream)"
  fi
  last="$(git -C "$AS_ROOT" log -1 --format='%h %ad %s' --date=short 2>/dev/null || true)"
else
  dirty="?"; ab_str="(no git)"; last=""
fi
# version comparison runs only when a plugin version argument is passed — a bare call produces no permanent false drift
if [ -n "$PLUGIN_VERSION" ]; then
  [ "$WS_VERSION" = "$PLUGIN_VERSION" ] && drift="✓ match" || drift="⚠ drift (plugin v$PLUGIN_VERSION)"
else
  drift="(no plugin version passed)"
fi

echo "## Version and environment"
if [ -n "$PLUGIN_VERSION" ]; then
  echo "- Workspace v$WS_VERSION | plugin v$PLUGIN_VERSION | $drift"
else
  echo "- Workspace v$WS_VERSION | plugin version not passed"
fi
echo "- git: dirty $dirty | $ab_str | latest commit $(trunc "${last:-—}" 60)"
echo

# --- progress overview: per-plan iteration counts + plan titles (escape-aware) ---
echo "## Progress overview"
overview="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations/index.md" 2>/dev/null | awk -F'|' '
  /^\| [0-9]/ {
    p=$3; gsub(/^ +| +$/, "", p)
    s=$5; gsub(/^ +| +$/, "", s)
    cnt[p]++
    if (s == "done") done[p]++
  }
  END { for (p in cnt) printf "%s %d %d\n", p, cnt[p], done[p]+0 }
' | sort || true)"
if [ -n "$overview" ]; then
  while read -r p total d; do
    [ -n "$p" ] || continue
    title="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v pid="${p#plan:}" -v esc="$ESC" '
      /^\| [0-9]/ {
        gsub(/^ +| +$/, "", $2)
        if ($2 == pid) { gsub(/^ +| +$/, "", $3); gsub(esc, "\\|", $3); print $3; exit }
      }
    ' || true)"
    [ -n "$title" ] || title="—"
    echo "- $p — $(trunc "$title" 40) — $total iterations ($d closed)"
  done <<< "$overview"
else
  echo "  (no iterations)"
fi
echo

# --- in progress ---
echo "## In progress"
active="$( { sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan.md" 2>/dev/null | awk -F'|' -v sec="$SEC_BASE" -v esc="$ESC" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| base:/ {
    gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); gsub(/^ +| +$/, "", $4)
    gsub(esc, "\\|", $3)
    print "- " $2 " — " $3 " (base " $4 ")"
  }
' || true
sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan.md" 2>/dev/null | awk -F'|' -v sec="$SEC_TODO" -v esc="$ESC" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ {
    gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); gsub(/^ +| +$/, "", $4)
    gsub(esc, "\\|", $3)
    line="- plan:" $2 " — " $3
    if ($4 != "" && $4 != "-") line=line " (" $4 ")"
    print line
  }
' || true
sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations.md" 2>/dev/null | awk -F'|' -v sec="$SEC_PROGRESS" -v esc="$ESC" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ {
    gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); gsub(/^ +| +$/, "", $4)
    gsub(esc, "\\|", $3); gsub(esc, "\\|", $4)
    print "- " $3 " — " $4 " (iteration_" $2 ")"
  }
' || true
sed "s/\\\\|/$ESC/g" "$AS_ROOT/exp.md" 2>/dev/null | awk -F'|' -v sec="$SEC_EXP_DOING" -v esc="$ESC" '
  $0 == ("## " sec) { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ {
    gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3)
    gsub(esc, "\\|", $3)
    print "- exp_" $2 " — " $3
  }
' || true; } )"
if [ -n "$active" ]; then
  echo "$active"
else
  echo "  ✓ none in progress"
fi
echo

# --- recent activity: four partitions — mainline (soft slot) / code commits (key code repos; an empty
# registry falls back to the host) / workspace events / ledger (agentspace bookkeeping). Event streams
# come from the index tables' own date columns (created/completed/started/closed/date/time), never from
# commits — some activity is recent without being a commit; the ledger stream maps the type prefix to a
# readable label (plan:→plan, fix:→fix …) instead of listing the bare commit name. A code-commit block =
# mechanical fact (sha/date/subject/stat/link back-reference) + a summary placeholder
# (`Summary[<sha>]: —`) the command-side subagent replaces with analyzed text — the slot is
# template-hardcoded, the content is agent analysis (soft), a failure keeps —. Partitions are capped
# independently and sorted date-descending inside; across streams the same-day order is the emission
# order (plan/iteration/notes/handoff) and the date is day-granular with no timestamp — that is the
# design's ceiling. Every read is guarded, a missing file is naturally an empty stream. The host log
# excludes workspace paths (relative to the host root; a nested workspace never leaks in, and a git
# pathspec matches only the top level for non-glob patterns, so a basename match would fail when nested).
commit_summary() {
  local line="$1" d="${1%% *}" s="${1#* }" t label matched=0
  t="${s%%:*}"
  case "$t" in
    plan) label="plan"; matched=1 ;;
    iteration|iterations) label="iteration"; matched=1 ;;
    notes|note) label="notes"; matched=1 ;;
    handoff) label="handoff"; matched=1 ;;
    update|upgrade) label="upgrade"; matched=1 ;;
    fix) label="fix"; matched=1 ;;
    feat|feature) label="feature"; matched=1 ;;
    docs) label="docs"; matched=1 ;;
    test|tests) label="test"; matched=1 ;;
    chore) label="chore"; matched=1 ;;
    refactor) label="refactor"; matched=1 ;;
    merge) label="merge"; matched=1 ;;
    release) label="release"; matched=1 ;;
    revert) label="revert"; matched=1 ;;
    *) label="commit" ;;
  esac
  # the prefix is stripped only when a known type matched — an unmatched subject (with ": " or a fixup! marker)
  # must be kept as-is, otherwise the head of the summary would be swallowed.
  if [ "$matched" -eq 1 ]; then
    s="${s#*:}"; s="${s# }"
  fi
  printf '%s %s: %s\n' "$d" "$label" "$s"
}

# Host SHA → link back-reference: close-iteration records
# `> host start/end commit: <sha>` in the iteration readme; matched by prefix (short sha, same abbrev rules as %h);
# a hit back-fills the plan via iterations/index.md, then the plan title via plan/index.md.
host_link() {
  local sha="$1" d id plan title
  d="$(grep -rlE "^> host .*commit: $sha" "$AS_ROOT"/iterations/iteration_*/readme.md 2>/dev/null | head -1 || true)"
  [ -n "$d" ] || return 0
  id="$(basename "$(dirname "$d")")"; id="${id#iteration_}"
  plan="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations/index.md" 2>/dev/null | awk -F'|' -v id="$id" '
    /^\| [0-9]/ { gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); if ($2 == id) { print $3; exit } }
  ' || true)"
  [ -n "$plan" ] || return 0
  title="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v pid="${plan#plan:}" -v esc="$ESC" '
    /^\| [0-9]/ { gsub(/^ +| +$/, "", $2); if ($2 == pid) { gsub(/^ +| +$/, "", $3); gsub(esc, "\\|", $3); print $3; exit } }
  ' || true)"
  printf 'iteration_%s · %s %s' "$id" "$plan" "$(trunc "${title:-—}" 30)"
}

# per-commit three-line block (stat / link back-reference / summary soft slot), shared by the registered repos and the host fallback.
emit_commit() {
  local repo="$1" sha="$2" date="$3" subj="$4" stats f i d link funit
  stats="$(git -C "$repo" show --format= --shortstat "$sha" 2>/dev/null | grep -E '[0-9]+ files? changed' | head -1 || true)"
  # an empty commit / a pure rename has no shortstat line → all three counts show 0; a merge prints
  # first-parent aggregate stats (git 2.39 measured) and parses normally.
  f="$(printf '%s' "$stats" | grep -oE '[0-9]+ files?' | grep -oE '[0-9]+' || true)"; [ -n "$f" ] || f=0
  i="$(printf '%s' "$stats" | grep -oE '[0-9]+ insertions?' | grep -oE '[0-9]+' || true)"; [ -n "$i" ] || i=0
  d="$(printf '%s' "$stats" | grep -oE '[0-9]+ deletions?' | grep -oE '[0-9]+' || true)"; [ -n "$d" ] || d=0
  link="$(host_link "$sha")"
  [ "$f" = "1" ] && funit="file" || funit="files"
  echo "- $sha · $date · $(trunc "$subj" 80)"
  echo "  Changes: $f $funit, +$i/-$d · Linked: ${link:-—}"
  echo "  Summary[$sha]: —"
}

echo "## Recent activity"
echo
echo "### Mainline"
echo "- Recent mainline: —"
echo
# code commits: registry-driven (a #### block per repo, last STATUS_REPO_COMMITS per repo);
# an empty registry falls back to single-host probing (old-behavior compatibility, marked "unregistered").
# A repo that contains the workspace excludes workspace paths (relative to the repo root; a nested
# workspace never leaks in, and a git pathspec matches only the top level for non-glob patterns).
repos_seen=0
repos_any=0
repos_out=""
while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  repos_seen=$((repos_seen + 1))
  [ -d "$repo" ] || continue
  if is_collapsed_lane "$repo"; then continue; fi
  repos_any=1
  block="#### $(basename "$repo") ($repo)$(lane_note "$repo")"$'\n'
  case "$AS_ROOT" in
    "$repo"/*)
      commits="$(git -C "$repo" log -"$STATUS_REPO_COMMITS" --format="%h%x1f%ad%x1f%s" --date=short -- . ":(exclude)${AS_ROOT#"$repo"/}" 2>/dev/null || true)" ;;
    *)
      commits="$(git -C "$repo" log -"$STATUS_REPO_COMMITS" --format="%h%x1f%ad%x1f%s" --date=short 2>/dev/null || true)" ;;
  esac
  if [ -n "$commits" ]; then
    while IFS="$(printf '\037')" read -r sha date subj; do
      [ -n "$sha" ] || continue
      block="$block$(emit_commit "$repo" "$sha" "$date" "$subj")"$'\n'
    done <<< "$commits"
  else
    block="$block  (no commits)"$'\n'
  fi
  repos_out="$repos_out$block"
done <<< "$repos_rows"
if [ "$repos_any" -eq 1 ]; then
  echo "### Code commits (key code repos · last $STATUS_REPO_COMMITS per repo)"
  printf '%s' "$repos_out"
else
  echo "### Code commits (host repo · last 5)"
  if [ "$HOST_OK" -eq 1 ]; then
    # Rows exist but all unusable (moved-away repos — doctor [14] reports
    # each stale row above) is distinct from an empty registry.
    if [ "$repos_seen" -gt 0 ]; then
      echo "  (registered repos all unavailable — falling back to host repo probing; see doctor [14])"
    else
      echo "  (unregistered — falling back to host repo probing; registering key code repos is recommended)"
    fi
    host_commits="$(git -C "$HOST_ROOT" log -5 --format="%h%x1f%ad%x1f%s" --date=short -- . ":(exclude)${AS_ROOT#"$HOST_ROOT"/}" 2>/dev/null || true)"
    if [ -n "$host_commits" ]; then
      while IFS="$(printf '\037')" read -r sha date subj; do
        [ -n "$sha" ] || continue
        emit_commit "$HOST_ROOT" "$sha" "$date" "$subj"
      done <<< "$host_commits"
    else
      echo "  (host has no commits)"
    fi
  else
    echo "  (no host repo)"
  fi
fi
echo
echo "### Workspace events (last 10)"
recent="$(
  {
    # Base: created / activated (review date) — the first column of a Base-section row is base:NNNN and
    # is split off from ordinary rows; rows never leave the index, old events drop out of the window by date.
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
      /^\| base:/ {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3)
        gsub(/^ +| +$/, "", $5); gsub(/^ +| +$/, "", $6)
        if ($5 != "") { gsub(esc, "\\|", $3); buf[++n] = $5 " base created: " $3 " (" $2 ")" }
        if ($6 != "") { gsub(esc, "\\|", $3); buf[++n] = $6 " base activated: " $3 " (" $2 ")" }
      }
      END { for (i = n; i >= 1; i--) print buf[i] }
    '
    # Plans: created (created date, only while open) / completed·failed·abandoned (completed date) — a plan
    # closed the same day is represented by its completed event, with no repeated created one, leaving room for the commit stream.
    # The index is appended at the end → END reverses it so the stream runs new→old.
    # With the | field separator the first column starts with | → $1 is always empty and the real columns start at $2 (ID) — same convention script-wide.
    # columns: $2 ID $3 plan $4 status $5 base $6 created $7 completed.
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
      /^\| [0-9]/ {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); gsub(/^ +| +$/, "", $4)
        gsub(/^ +| +$/, "", $6); gsub(/^ +| +$/, "", $7)
        if ($6 != "" && $7 == "") { gsub(esc, "\\|", $3); buf[++n] = $6 " plan created: " $3 " (plan:" $2 ")" }
        if ($7 != "") {
          k = ($4 == "failed" ? "failed" : ($4 == "abandoned" ? "abandoned" : "completed"))
          gsub(esc, "\\|", $3); buf[++n] = $7 " plan " k ": " $3 " (plan:" $2 ")"
        }
      }
      END { for (i = n; i >= 1; i--) print buf[i] }
    '
    # Iterations: opened (started date, only while open) / closed (completed date); same reversal
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations/index.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
      /^\| [0-9]/ {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $4)
        gsub(/^ +| +$/, "", $6); gsub(/^ +| +$/, "", $7)
        if ($6 != "" && $7 == "") { gsub(esc, "\\|", $4); buf[++n] = $6 " iteration opened: " $4 " (iteration_" $2 ")" }
        if ($7 != "") { gsub(esc, "\\|", $4); buf[++n] = $7 " iteration closed: " $4 " (iteration_" $2 ")" }
      }
      END { for (i = n; i >= 1; i--) print buf[i] }
    '
    # Experiments: registered (created date, only while open) / completed (completed date, incl. failed/abandoned); same reversal.
    # exp/index.md columns: $2 ID $3 experiment $4 status $9 created $10 completed.
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/exp/index.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
      /^\| [0-9]/ {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3); gsub(/^ +| +$/, "", $4)
        gsub(/^ +| +$/, "", $9); gsub(/^ +| +$/, "", $10)
        if ($9 != "" && $10 == "") { gsub(esc, "\\|", $3); buf[++n] = $9 " exp registered: " $3 " (exp_" $2 ")" }
        if ($10 != "") {
          k = ($4 == "failed" ? "failed" : ($4 == "abandoned" ? "abandoned" : "completed"))
          gsub(esc, "\\|", $3); buf[++n] = $10 " exp " k ": " $3 " (exp_" $2 ")"
        }
      }
      END { for (i = n; i >= 1; i--) print buf[i] }
    '
    # Notes: added (date column; same table and shape as the NOTES count). notes.md inserts rows after the header
    # (the doctor --fix notes_insert_row), so file order is new→old and no reversal is needed.
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/notes.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
      /^\|[ :|-]*-[ :|-]*\|$/ { seen=1; next }
      seen && /^\| / {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $6)
        if ($6 != "") { gsub(esc, "\\|", $2); print $6 " note added: " $2 }
      }
    '
    # Handoffs: produced (pending items, time column). Same shape as the session entry, scoped to the ## Handoffs section;
    # rows are inserted after the table header by as_insert_row, so file order is new→old and no reversal is needed.
    sed "s/\\\\|/$ESC/g" "$AS_ROOT/handoff/index.md" 2>/dev/null | awk -F'|' -v sec="$SEC_HANDOFF" -v esc="$ESC" '
      $0 == ("## " sec) { in_sec=1; next }
      /^## / { in_sec=0 }
      in_sec && /^\| / && !/^\| *name *\|/ && !/^\|[ :|-]*-[ :|-]*\|$/ {
        gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $5)
        if ($5 != "") { gsub(esc, "\\|", $2); print $5 " handoff produced: " $2 }
      }
    '
  } | sort -s -k1,1r | head -10 || true
)"
if [ -n "$recent" ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    echo "- $(trunc "$line" 60)"
  done <<< "$recent"
else
  echo "  (no activity)"
fi
echo
echo "### Ledger (agentspace bookkeeping · last 5)"
if [ "$git_ok" -eq 1 ]; then
  ledger="$(git -C "$AS_ROOT" log -5 --format='%ad %s' --date=short 2>/dev/null | while IFS= read -r line; do
    [ -n "$line" ] || continue
    commit_summary "$line"
  done || true)"
  if [ -n "$ledger" ]; then
    printf '%s\n' "$ledger" | while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "- $(trunc "$line" 60)"
    done
  else
    echo "  (no ledger entries)"
  fi
else
  echo "  (no ledger entries)"
fi
echo

# --- soft alerts: entry-file row-shape validation + version drift + uncommitted + doctor ---
alerts=""
for f in plan.md plan/index.md iterations.md iterations/index.md exp.md exp/index.md notes.md register.md env.md utils.md data.md handoff/index.md; do
  [ -f "$AS_ROOT/$f" ] || continue
  a="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/$f" 2>/dev/null | awk -F'|' -v f="$f" '
    /^## / { sec=$0; sub(/^## +/, "", sec); expect=0; next }
    /^\|[ :|-]*-[ :|-]*\|$/ { expect=NF; next }
    /^\| / && expect > 0 && NF != expect {
      printf "  ⚠ shape: %s %s section row %d has %d columns != header %d columns\n", f, sec, NR, NF, expect
    }
  ' || true)"
  # append only when something was actually produced — appending an empty output leaves one blank line per file
  [ -n "$a" ] && alerts+="$a"$'\n'
done
if [ "${BASE_DRAFT:-0}" -gt 0 ]; then
  alerts+="  ⚠ base: $BASE_DRAFT base plan(s) awaiting the user's review (the draft is written, waiting for the user's comments on the file)"$'\n'
fi
if [ -n "$PLUGIN_VERSION" ] && [ "$WS_VERSION" != "$PLUGIN_VERSION" ]; then
  alerts+="  ⚠ version: workspace v$WS_VERSION != plugin v$PLUGIN_VERSION"$'\n'
fi
if [ "$git_ok" -eq 1 ] && [ "${dirty:-0}" != "0" ]; then
  alerts+="  ⚠ git: $dirty uncommitted change(s)"$'\n'
fi
case "$DOC" in
  0) ;;
  "?") alerts+="  ⚠ doctor: cannot run"$'\n' ;;
  *) alerts+="  ⚠ doctor: $DOC issues (run /agentspace-doctor)"$'\n' ;;
esac
n_alerts="$(printf '%s' "$alerts" | grep -c '^  ⚠' || true)"

echo "## Soft alerts (${n_alerts:-0})"
if [ "${n_alerts:-0}" -gt 0 ]; then
  printf '%s' "$alerts"
else
  echo "  ✓ no soft alerts"
fi
echo

# --- session entry ---
echo "## Session entry"
# Latest-close anchor: the most recently closed iteration (largest completed date) + the host
# end commit it recorded (written by close-iteration). With no work in progress it is the
# context anchor for reopening a session — title / close date / host SHA in one place.
LATEST_CLOSED="$(sed "s/\\\\|/$ESC/g" "$AS_ROOT/iterations/index.md" 2>/dev/null | awk -F'|' -v esc="$ESC" '
  /^\| [0-9]/ {
    gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $4); gsub(/^ +| +$/, "", $7)
    # several closes on one day: take the later row (the index appends at the end, later = newer) → >= not >
    if ($7 != "" && $7 >= best) { best=$7; id=$2; title=$4 }
  }
  END { if (best != "") { gsub(esc, "\\|", title); print id "|" best "|" title } }
' || true)"
if [ -n "$LATEST_CLOSED" ]; then
  lid="${LATEST_CLOSED%%|*}"; lrest="${LATEST_CLOSED#*|}"; ldate="${lrest%%|*}"; ltitle="${lrest#*|}"
  lsha="$(grep -E '^> host end commit: [0-9a-f]+' "$AS_ROOT/iterations/iteration_$lid/readme.md" 2>/dev/null | head -1 | grep -oE '[0-9a-f]{4,40}' || true)"
  echo "- Last closed: iteration_$lid — $(trunc "$ltitle" 40) ($ldate closed · host ${lsha:-—})"
else
  echo "  ✓ no closed iterations"
fi
echo
# handoff rows are machine-generated by handoff.sh with constrained fields (name/desc carry no raw |, and the
# row shape is checked below), so no \037 shielding is needed — raw parsing plus a malformed-row fallback is enough
if [ -d "$AS_ROOT/handoff" ] && [ -f "$AS_ROOT/handoff/index.md" ]; then
  rows="$(awk -v sec="## $SEC_HANDOFF" '
    $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; next }
    /^## / { in_sec=0 }
    in_sec && /^\| / && !/^\| *name *\|/ && !/^\|[ :|-]*-[ :|-]*\|$/ { print }
  ' "$AS_ROOT/handoff/index.md" 2>/dev/null || true)"
  entries=""; count=0; found=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    tmp="${line#| }"; name="${tmp%% | *}"; rest="${tmp#* | }"
    date="${rest##* | }"; date="${date% |}"
    nodate="${rest% | *}"; loc="${nodate##* | }"; desc="${nodate%% | *}"
    if [ -z "$name" ] || [ -z "$loc" ] || [[ "$name" == *'|'* ]] || [[ "$loc" != handoff_*.md ]] || [[ "$loc" == */* ]] || [[ "$date" != [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] ]]; then
      entries+="  (malformed row: $line)"$'\n'
      found=1; count=$((count+1))
      continue
    fi
    [ -n "$desc" ] || desc="—"
    marker=""
    if [ ! -e "$AS_ROOT/handoff/$loc" ]; then
      marker=" (file missing — see doctor [10])"
    elif grep -Fq '> Status: kept (--keep,' "$AS_ROOT/handoff/$loc" 2>/dev/null; then
      marker=" (--keep kept)"
    elif [ -n "$(find "$AS_ROOT/handoff/$loc" -mtime "+$((STALE_DAYS - 1))" 2>/dev/null)" ]; then
      marker=" ⚠ stale (>$STALE_DAYS days unconsumed — see doctor [11])"
    fi
    entries+="  - $name | $desc | $date$marker"$'\n'
    found=1; count=$((count+1))
  done <<< "$rows"
  if [ "$found" -eq 1 ]; then
    echo "- Handoffs: $count pending"
    printf '%s' "$entries"
  else
  echo "  ✓ empty"
  fi
else
  echo "  (no handoff module)"
fi
