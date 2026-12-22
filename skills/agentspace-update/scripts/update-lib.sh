#!/usr/bin/env bash
# Shared helpers for the update scripts (update-preflight.sh, update-assets.sh,
# update-verify.sh). Sourced, never run directly.
#
# Sourcing contract: the caller sets UL_PROJECT_ROOT to the project root that
# contains the ledger directory (AGENTSPACE/) BEFORE sourcing this file. The
# project root is always explicit — no upward walk: an ancestor workspace must
# never be picked by accident.
#
# The plugin's canonical lib.sh is sourced first so as_die / as_atomic_write /
# as_lock come from one place; AS_ROOT is then re-pointed at the ledger, which
# makes as_lock serialize these writes with the workspace's own scripts.
#
# Exit-code convention for every update script: 0 ok, 1 blocked/failed,
# 3 usage error.

UL_LIB_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# Plugin root = repo root (scripts/ -> agentspace-update/ -> skills/ -> root).
PLUGIN_ROOT="$(cd -P "$UL_LIB_DIR/../../.." && pwd -P)"
ASSETS="$PLUGIN_ROOT/skills/agentspace-init/assets/agentspace"
VERSIONS="$PLUGIN_ROOT/skills/agentspace-update/versions"
UL_PROJECT_ROOT="${UL_PROJECT_ROOT:-}"
if [ -d "$UL_PROJECT_ROOT/AGENTSPACE" ]; then
  WS="$(cd -P "$UL_PROJECT_ROOT/AGENTSPACE" && pwd -P)"
else
  WS="$UL_PROJECT_ROOT/AGENTSPACE"
fi

. "$ASSETS/scripts/lib.sh"
# lib.sh derived AS_ROOT from its own asset location; every write helper must
# operate on the ledger instead.
AS_ROOT="$WS"

# Toolchain gate for the commands the update scripts add on top of lib.sh's own
# list (lib.sh already gates grep awk sed find date tr mkdir mktemp git head du).
for _ul_cmd in sort cut wc cmp diff cat cp basename dirname tail chmod mv rm; do
  if ! command -v "$_ul_cmd" >/dev/null 2>&1; then
    as_die "required command not found: $_ul_cmd"
  fi
done
unset _ul_cmd

# Gitignore region marker. The managed region ends at this line; everything
# below it belongs to the user and is preserved verbatim. The line itself is
# shipped by the asset .gitignore, so its wording is a contract with
# skills/agentspace-init/assets/agentspace/.gitignore (verify-release compares
# the two).
# shellcheck disable=SC2034
readonly UL_GITIGNORE_MARKER="# ---- agentspace user region (copied verbatim on update) ----"
# The marker spelling a workspace initialized before this release carries. Every
# helper below accepts both: a file written under the older asset must still be
# read as a marked file — read as a pre-marker one, its whole managed region
# would migrate into the user region.
readonly UL_GITIGNORE_MARKER_LEGACY="# ---- agentspace 自定区(更新时逐字保留) ----"
readonly UL_GITIGNORE_MIGRATED_COMMENT="# ignore rules below were migrated from the old .gitignore by the plugin update"
# Separator used by ul_gitignore_split between the managed and the user block.
readonly UL_GITIGNORE_SPLIT="# ---- update-lib: user region below ----"

# key: value line (the update scripts' whole output format).
ul_kv() { printf '%s: %s\n' "$1" "$2"; }

# Strict N.N.N version.
ul_ver_valid() { printf '%s' "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; }

# Numeric per-component comparison of two strict N.N.N versions: -1 / 0 / 1.
# Keep in sync with ver_cmp in update-version.sh — that script is deliberately standalone.
ul_ver_cmp() {
  local a="$1" b="$2" i ai bi
  for i in 1 2 3; do
    case "$i" in
      1) ai="${a%%.*}"; bi="${b%%.*}" ;;
      2) ai="${a#*.}"; ai="${ai%%.*}"; bi="${b#*.}"; bi="${bi%%.*}" ;;
      3) ai="${a##*.}"; bi="${b##*.}" ;;
    esac
    ai=$((10#$ai)); bi=$((10#$bi))
    if [ "$ai" -lt "$bi" ]; then printf '%s\n' -1; return 0; fi
    if [ "$ai" -gt "$bi" ]; then printf '%s\n' 1; return 0; fi
  done
  printf '%s\n' 0
}

# Version string of a marker/architecture JSON file: the value on its
# "version": "…" line. Empty when the file or the line is absent. The value is
# returned as written — validity is the caller's decision.
ul_json_version() {
  local f="$1" v
  [ -f "$f" ] || return 0
  v="$(grep -m1 '"version"[[:space:]]*:' "$f" 2>/dev/null | sed 's/.*"version"[[:space:]]*:[[:space:]]*"//; s/".*$//' || true)"
  printf '%s\n' "$v"
}

ul_marker_version() { ul_json_version "$WS/.agentspace-version.json"; }
ul_arch_version() { ul_json_version "$WS/.agentspace-architecture.json"; }

# Every X.Y.Z with an architecture archive, version-sorted ascending.
ul_archives() {
  local d
  for d in "$VERSIONS"/v*/; do
    [ -f "$d/architecture.json" ] || continue
    basename "$d" | sed 's/^v//'
  done | sort -t. -k1,1n -k2,2n -k3,3n
}

# Physical git top-level of <dir>; empty when it is not inside a work tree.
ul_git_top() {
  local d="$1" top
  [ -n "$d" ] && [ -d "$d" ] || return 0
  top="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || return 0
  (cd -P "$top" 2>/dev/null && pwd -P) || true
}

# 0 only when the ledger has a git repository of its own: .git present AND the
# physical top-level resolving from it is the ledger itself. A missing .git
# makes every git command fall through to the host repository. A .git FILE or
# symlink is only accepted for a genuine linked worktree — its gitdir must sit
# under some repo's .git/worktrees/ and that worktree's gitdir back-link must
# point at this ledger; anything else is a foreign gitdir wearing the ledger's
# worktree, and tag/reset/commit would run on foreign history.
ul_ledger_own_repo() {
  [ -e "$WS/.git" ] || return 1
  [ "$(ul_git_top "$WS")" = "$WS" ] || return 1
  if [ -L "$WS/.git" ]; then
    return 1
  fi
  if [ -f "$WS/.git" ]; then
    local tgt repo wtname back
    tgt="$(sed -n 's/^gitdir:[[:space:]]*//p' "$WS/.git" 2>/dev/null | head -1)"
    [ -n "$tgt" ] || return 1
    case "$tgt" in
      /*) ;;
      *) tgt="$WS/$tgt" ;;
    esac
    tgt="$(cd -P "$(dirname "$tgt")" 2>/dev/null && pwd -P)/$(basename "$tgt")" || return 1
    case "$tgt" in
      */.git/worktrees/*) ;;
      *) return 1 ;;
    esac
    repo="${tgt%%/.git/worktrees/*}"
    wtname="${tgt#*/.git/worktrees/}"
    case "$wtname" in
      */*|"") return 1 ;;
    esac
    [ -f "$repo/.git/worktrees/$wtname/gitdir" ] || return 1
    back="$(tr -d ' \t\n\r' < "$repo/.git/worktrees/$wtname/gitdir" 2>/dev/null || true)"
    [ "$back" = "$WS/.git" ] || return 1
  fi
  return 0
}

# Plugin-managed files, workspace-relative: scripts/*, templates/* and
# .gitignore. Everything else in the ledger is user-owned.
ul_managed_files() {
  local f
  for f in "$ASSETS"/scripts/*; do
    [ -f "$f" ] || continue
    printf 'scripts/%s\n' "$(basename "$f")"
  done
  for f in "$ASSETS"/templates/*; do
    [ -f "$f" ] || continue
    printf 'templates/%s\n' "$(basename "$f")"
  done
  if [ -d "$ASSETS/rule" ]; then
    for f in "$ASSETS"/rule/*; do
      [ -f "$f" ] || continue
      printf 'rule/%s\n' "$(basename "$f")"
    done
  fi
  printf '%s\n' .gitignore
}

# Lexical normalization of a path: "." dropped, "x/.." folded. Leading ".."
# components of a relative path are kept — they say the path leaves its base,
# which callers must be able to see. Symlinks are not resolved.
ul_normpath() {
  printf '%s\n' "$1" | awk '
    {
      n = 0; abs = (substr($0, 1, 1) == "/")
      m = split($0, part, "/")
      for (i = 1; i <= m; i++) {
        c = part[i]
        if (c == "" || c == ".") continue
        if (c == "..") {
          if (n > 0 && comp[n] != "..") n--
          else if (!abs) comp[++n] = ".."
          continue
        }
        comp[++n] = c
      }
      s = abs ? "/" : ""
      for (i = 1; i <= n; i++) { s = s comp[i]; if (i < n) s = s "/" }
      print s
    }'
}

# Percent-decoded spelling of a link target: every %XX hex pair becomes its
# byte. A target without any pair comes back unchanged.
ul_pct_decode() {
  printf '%s\n' "$1" | awk '
    function hexchr(h, lo, hi) {
      h = tolower(h)
      lo = index("0123456789abcdef", substr(h, 1, 1)) - 1
      hi = index("0123456789abcdef", substr(h, 2, 1)) - 1
      return sprintf("%c", lo * 16 + hi)
    }
    {
      s = $0
      out = ""
      while (match(s, /%[0-9a-fA-F][0-9a-fA-F]/) > 0) {
        out = out substr(s, 1, RSTART - 1) hexchr(substr(s, RSTART + 1, 2))
        s = substr(s, RSTART + 3)
      }
      print out s
    }'
}

# 0 when the link target <tgt> written in ledger file <rel> exists. Markdown
# renders %XX in a target as the decoded byte, so a percent-encoded target is
# looked up under both spellings: it is broken only when neither exists. With
# a tag, a target inside the ledger is looked up in the tag's tree. A target
# that leaves the ledger — absolute, or resolving above its root — is never
# part of the tree, so it is looked up on the filesystem in both modes.
ul_link_exists() {
  local rel="$1" tgt="$2" tag="${3:-}" d p pd dec
  dec="$(ul_pct_decode "$tgt")"
  case "$tgt" in
    /*)
      if [ -e "$tgt" ]; then return 0; fi
      if [ "$dec" != "$tgt" ]; then
        if [ -e "$dec" ]; then return 0; fi
      fi
      return 1
      ;;
  esac
  d="$(dirname "$rel")"
  p="$(ul_normpath "$d/$tgt")"
  case "$p" in
    ..|../*)
      if [ -e "$WS/$d/$tgt" ]; then return 0; fi
      if [ "$dec" != "$tgt" ]; then
        if [ -e "$WS/$d/$dec" ]; then return 0; fi
      fi
      return 1
      ;;
  esac
  pd="$p"
  if [ "$dec" != "$tgt" ]; then
    pd="$(ul_normpath "$d/$dec")"
    case "$pd" in
      ..|../*)
        if [ -e "$WS/$d/$dec" ]; then return 0; fi
        return 1
        ;;
    esac
  fi
  if [ -n "$tag" ]; then
    if git -C "$WS" cat-file -e "$tag:$p" 2>/dev/null; then return 0; fi
    if [ "$pd" != "$p" ]; then
      if git -C "$WS" cat-file -e "$tag:$pd" 2>/dev/null; then return 0; fi
    fi
    return 1
  fi
  if [ -e "$WS/$p" ]; then return 0; fi
  if [ "$pd" != "$p" ]; then
    if [ -e "$WS/$pd" ]; then return 0; fi
  fi
  return 1
}

# 0 when <rel> is a plain relative path: no leading "/", no ".." component.
ul_rel_path_ok() {
  local p="$1"
  [ -n "$p" ] || return 1
  case "$p" in /*) return 1 ;; esac
  case "/$p/" in */../*) return 1 ;; esac
  return 0
}

# Symlink components of <rel> (cumulative prefixes that are symlinks), printed
# workspace-relative. Writing through any of them would leave the workspace.
ul_symlink_components() {
  local rest="$1" prefix="" c
  while [ -n "$rest" ]; do
    c="${rest%%/*}"
    case "$rest" in
      */*) rest="${rest#*/}" ;;
      *) rest="" ;;
    esac
    [ -n "$c" ] || continue
    if [ -z "$prefix" ]; then prefix="$c"; else prefix="$prefix/$c"; fi
    if [ -L "$WS/$prefix" ]; then printf '%s\n' "$prefix"; fi
  done
  return 0
}

# Every path in the managed set that must not be a symlink: the two managed
# directories, the managed file destinations, and .gitignore.
ul_symlink_offenders() {
  local rel
  for rel in scripts templates .gitignore; do
    if [ -L "$WS/$rel" ]; then printf '%s\n' "$rel"; fi
  done
  ul_managed_files | while IFS= read -r rel; do
    if [ -L "$WS/$rel" ]; then printf '%s\n' "$rel"; fi
  done
  return 0
}

# 0 when the file looks binary (non-empty and not text for grep).
ul_is_binary() {
  local f="$1"
  [ -s "$f" ] || return 1
  LC_ALL=C grep -Iq . "$f" 2>/dev/null && return 1
  return 0
}

# ---- .gitignore regions ----
# Managed region = up to and including the marker line; the user region is
# everything after it and is preserved verbatim across updates.
# 0 when <file> carries the region marker in either spelling.
ul_gitignore_has_marker() {
  [ -f "$1" ] || return 1
  grep -Fqx -e "$UL_GITIGNORE_MARKER" -e "$UL_GITIGNORE_MARKER_LEGACY" -- "$1" 2>/dev/null
}

# Number of marker lines in <file> (0 when the file is absent).
ul_gitignore_marker_count() {
  local f="$1" n
  [ -f "$f" ] || { printf '0\n'; return 0; }
  n="$(grep -Fxc -e "$UL_GITIGNORE_MARKER" -e "$UL_GITIGNORE_MARKER_LEGACY" -- "$f" 2>/dev/null || true)"
  printf '%s\n' "${n:-0}"
}

ul_gitignore_managed_region() {
  local file="$1"
  [ -f "$file" ] || return 0
  UL_MARKER="$UL_GITIGNORE_MARKER" UL_MARKER_LEGACY="$UL_GITIGNORE_MARKER_LEGACY" awk '
    BEGIN { m = ENVIRON["UL_MARKER"]; l = ENVIRON["UL_MARKER_LEGACY"] }
    { print; if ($0 == m || $0 == l) exit }
  ' "$file"
}

ul_gitignore_user_region() {
  local file="$1"
  [ -f "$file" ] || return 0
  UL_MARKER="$UL_GITIGNORE_MARKER" UL_MARKER_LEGACY="$UL_GITIGNORE_MARKER_LEGACY" awk '
    BEGIN { m = ENVIRON["UL_MARKER"]; l = ENVIRON["UL_MARKER_LEGACY"]; seen = 0 }
    !seen { if ($0 == m || $0 == l) seen = 1; next }
    { print }
  ' "$file"
}

# Two blocks (managed, user region) separated by one sentinel line. A file
# without the marker yields the whole content as managed and an empty user
# region (legacy layout).
ul_gitignore_split() {
  local file="$1"
  if [ ! -f "$file" ]; then
    printf '%s\n' "$UL_GITIGNORE_SPLIT"
    return 0
  fi
  UL_MARKER="$UL_GITIGNORE_MARKER" UL_MARKER_LEGACY="$UL_GITIGNORE_MARKER_LEGACY" UL_SPLIT="$UL_GITIGNORE_SPLIT" awk '
    BEGIN { m = ENVIRON["UL_MARKER"]; l = ENVIRON["UL_MARKER_LEGACY"]; done = 0 }
    !done && ($0 == m || $0 == l) { print; print ENVIRON["UL_SPLIT"]; done = 1; next }
    { print }
    END { if (!done) print ENVIRON["UL_SPLIT"] }
  ' "$file"
}

# Rules the plugin owned before the marker existed (a pre-marker .gitignore).
ul_gitignore_legacy_rules() {
  cat <<'EOF'
iterations/*/data/
iterations/latest
plan/*/*/content/runs/*
!plan/*/*/content/runs/.gitkeep
data/
.scripts.lock/
.scripts-tmp.*/
.DS_Store
handoff/handoff_*.md
.agentspace-parallel-workspace.txt
EOF
}

# Comment lines the plugin itself shipped in the pre-marker .gitignore: its
# section banners and its commented-out suggestions. In a pre-marker file
# every OTHER comment line is user content and migrates with the user's rules.
# The list is matched byte for byte against a .gitignore an existing workspace
# still carries, so these spellings are the text of a historical asset: a
# comment line they do not name counts as the user's and is never touched.
ul_gitignore_legacy_comments() {
  cat <<'EOF'
# ---- 实验数据: 全量本地保存, 不入 git ----
# latest 软连接: 脚本运行时状态, 契约禁止引用(id 才是引用形态), 不入 git
# ---- exp 完整实验记录: 本机全量, 不入 git ----
# ---- plan run artifacts: local-only, never committed ----
# ---- 公用数据: 全部不入 git (训练集/模型权重/软连接等) ----
# ---- 脚本并发锁与临时目录(运行产物; 被强杀时可能残留, 不应入 git) ----
# ---- 一次性会话交接文件(读后即销毁; index.md 仍入 git) ----
# ---- 并行协同工作区表(运行数据; 由 scripts/parallel-workspace.sh 维护, 不入 git) ----
# ---- 其他不由 agent 生成/改动的内容, 按项目需要取消注释/补充 ----
# *.log
# *.out
# __pycache__/
# .ipynb_checkpoints/
# wandb/
# checkpoints/
# runs/
EOF
}

# User content found in a pre-marker .gitignore, original order: every
# non-blank line outside the legacy managed set (rules and the plugin's own
# comment lines). Comment lines are compared with trailing whitespace
# stripped; a user's comment above their rule survives next to it.
ul_gitignore_legacy_user_lines() {
  local file="$1"
  [ -f "$file" ] || return 0
  UL_LEGACY="$(ul_gitignore_legacy_rules)" UL_COMMENTS="$(ul_gitignore_legacy_comments)" awk '
    BEGIN {
      n = split(ENVIRON["UL_LEGACY"], a, "\n")
      for (i = 1; i <= n; i++) if (a[i] != "") legacy[a[i]] = 1
      m = split(ENVIRON["UL_COMMENTS"], c, "\n")
      for (i = 1; i <= m; i++) {
        if (c[i] == "") continue
        s = c[i]
        sub(/[ \t]+$/, "", s)
        legacy[s] = 1
      }
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/) next
      if (line in legacy) next
      if (line ~ /^[[:space:]]*#/) {
        cmp = line
        sub(/[ \t]+$/, "", cmp)
        if (cmp in legacy) next
      }
      print line
    }
  ' "$file"
}

# Number of user ignore rules in <file> (blank and comment lines excluded —
# a user comment is content, not a rule).
ul_gitignore_user_line_count() {
  local f="$1"
  if ul_gitignore_has_marker "$f"; then
    ul_gitignore_user_region "$f" | grep -vcE '^[[:space:]]*(#|$)' || true
  else
    ul_gitignore_legacy_user_lines "$f" | grep -vcE '^[[:space:]]*(#|$)' || true
  fi
}

# Full new .gitignore content: the asset's managed region followed by the
# workspace file's user region. A pre-marker file contributes its user rules in
# original order behind a provenance comment.
ul_gitignore_merged() {
  local wsfile="$1" managed user migrated=""
  managed="$(ul_gitignore_managed_region "$ASSETS/.gitignore")"
  if ul_gitignore_has_marker "$wsfile"; then
    user="$(ul_gitignore_user_region "$wsfile")"
  else
    user="$(ul_gitignore_legacy_user_lines "$wsfile")"
    if [ -n "$user" ]; then
      migrated="$UL_GITIGNORE_MIGRATED_COMMENT
$user"
      user="$migrated"
    fi
  fi
  printf '%s\n' "$managed"
  if [ -n "$user" ]; then printf '%s\n' "$user"; fi
  return 0
}

# Broken relative markdown links in ledger .md files, as file<TAB>target.
# worktree: tracked + untracked-not-ignored files, existence by filesystem.
# tree:     files of <tag>, existence inside <tag>.
ul_broken_links() {
  local mode="$1" tag="${2:-}" rel content
  if [ "$mode" = "tree" ]; then
    git -C "$WS" ls-tree -r -z --name-only "$tag" 2>/dev/null | while IFS= read -r -d '' rel; do
      case "$rel" in *.md) ;; *) continue ;; esac
      content="$(git -C "$WS" show "$tag:$rel" 2>/dev/null || true)"
      printf '%s\n' "$content" | ul_link_targets | while IFS= read -r tgt; do
        [ -n "$tgt" ] || continue
        ul_link_exists "$rel" "$tgt" "$tag" || printf '%s\t%s\n' "$rel" "$tgt"
      done
    done || true
    return 0
  fi
  git -C "$WS" ls-files -z --cached --others --exclude-standard 2>/dev/null | while IFS= read -r -d '' rel; do
    case "$rel" in *.md) ;; *) continue ;; esac
    [ -f "$WS/$rel" ] || continue
    ul_link_targets < "$WS/$rel" | while IFS= read -r tgt; do
      [ -n "$tgt" ] || continue
      ul_link_exists "$rel" "$tgt" "" || printf '%s\t%s\n' "$rel" "$tgt"
    done
  done || true
  return 0
}

# Link targets of a markdown stream, one per line — the spelling as written in
# the file: every ](target), every reference-style definition line
# "[label]: target", and angle-bracket targets <…>; balanced parentheses in a
# target are kept whole. Fenced blocks (``` and ~~~) are skipped — example
# links in them are not scanned — and so is the content of HTML comments. A
# comment that never closes is damaged text, not a comment: what follows it is
# scanned like any other content once the file ends. http(s)/mailto/# targets,
# "…" titles and #anchor suffixes are dropped.
ul_link_targets() {
  awk '
    function flush_target(tgt) {
      gsub(/^[ \t\r]+|[ \t\r]+$/, "", tgt)
      if (tgt ~ /^(https?:\/\/|mailto:|#)/) return
      sub(/#.*$/, "", tgt)
      sub(/[ \t]+".*$/, "", tgt)
      sub(/[ \t]+[(].*$/, "", tgt)
      gsub(/^[ \t\r]+|[ \t\r]+$/, "", tgt)
      if (tgt == "") return
      print tgt
    }
    # every link target written on one comment-free piece of text
    function scan(text,   p, rest, gt, depth, q, i, c) {
      if (match(text, /^[ \t]*\[[^]]+\]:[ \t]+/)) { flush_target(substr(text, RSTART + RLENGTH)); return }
      while ((p = index(text, "](")) > 0) {
        rest = substr(text, p + 2)
        if (substr(rest, 1, 1) == "<") {
          gt = index(rest, ">")
          if (gt == 0) { text = rest; continue }
          flush_target(substr(rest, 2, gt - 2))
          text = substr(rest, gt + 1)
          continue
        }
        depth = 1; q = 0
        for (i = 1; i <= length(rest); i++) {
          c = substr(rest, i, 1)
          if (c == "(") depth++
          else if (c == ")") { depth--; if (depth == 0) { q = i; break } }
        }
        if (q == 0) break
        flush_target(substr(rest, 1, q - 1))
        text = substr(rest, q + 1)
      }
    }
    # one comment-free piece of a line: a fence delimiter outside any comment
    # toggles the fence, other text is scanned when not inside a fence
    function piece(text) {
      if (text ~ /^[ \t]*(```|~~~)/) { fence = !fence; return }
      if (!fence && text != "") scan(text)
    }
    # feed a stretch of text that starts outside a comment: comments are
    # stripped (their content is never scanned); inside a fence nothing is
    # stripped, and the content of a fence is not markup
    function feed(text,   c, e) {
      if (fence) { piece(text); return }
      while (1) {
        c = index(text, "<!--")
        if (c == 0) { piece(text); return }
        piece(substr(text, 1, c - 1))
        text = substr(text, c + 4)
        e = index(text, "-->")
        if (e == 0) {
          # the comment does not close on this line: hold what follows until
          # it does — or until the file ends, which makes it damaged text
          # rather than a comment (see END)
          inc = 1; nc = 0
          if (text != "") held[++nc] = text
          return
        }
        text = substr(text, e + 3)
        if (fence) { piece(text); return }
      }
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (inc) {
        e = index(line, "-->")
        if (e == 0) { held[++nc] = line; next }
        inc = 0
        feed(substr(line, e + 3))
        next
      }
      feed(line)
    }
    END {
      # a comment that never closed is not a comment: its held lines are
      # content after all (fences are not re-tracked in that damaged tail)
      if (inc) for (i = 1; i <= nc; i++) scan(held[i])
    }
'
}

# Broken links the shipped entry files carry themselves, as file<TAB>target:
# a target that neither the asset tree nor the workspace holds (a template
# example, the iterations/latest pointer before the first iteration). Such a
# link exists from the first day of a workspace; an update that installs its
# file did not break it.
ul_asset_broken_links() {
  local rel tgt d
  (cd "$ASSETS" && find . -type f -name '*.md' -not -path './templates/*' -not -path './scripts/*' 2>/dev/null | sed 's|^\./||') \
    | while IFS= read -r rel; do
      d="$(dirname "$rel")"
      ul_link_targets < "$ASSETS/$rel" | while IFS= read -r tgt; do
        [ -n "$tgt" ] || continue
        case "$tgt" in /*) continue ;; esac
        [ -e "$ASSETS/$d/$tgt" ] && continue
        printf '%s\t%s\n' "$rel" "$tgt"
      done
    done | sort -u
  return 0
}

# Token occurrences in tracked + untracked-not-ignored text files:
# file<TAB>count, plus an 'immutable' third column for plan package contracts
# (plan/*/*/plan.md). scripts/ (plugin-managed code) and binary files are not
# scanned. Untracked files are in scope: a reference created by the update
# itself must be counted the same as an old one.
ul_refscan() {
  local rel n t c
  [ "$#" -gt 0 ] || return 0
  ul_ledger_own_repo || return 0
  git -C "$WS" ls-files -z --cached --others --exclude-standard 2>/dev/null | while IFS= read -r -d '' rel; do
    case "$rel" in scripts/*) continue ;; esac
    [ -f "$WS/$rel" ] || continue
    if ul_is_binary "$WS/$rel"; then continue; fi
    n=0
    for t in "$@"; do
      [ -n "$t" ] || continue
      case "$t" in
        '## '*|'> '*)
          # A heading or status-line marker is a reference only at the start of
          # a line: historical prose that quotes `## 结果` mid-sentence is user
          # content, not an un-migrated section.
          c="$(awk -v t="$t" '
            { l = $0
              if (l ~ /^[ \t]{0,3}(```|~~~)/) { fence = !fence; next }
              if (fence) next
              if (comment) { if (index(l, "-->") > 0) comment = 0; next }
              if (index(l, "<!--") > 0 && index(l, "-->") == 0) { comment = 1; next }
              sub(/^[ \t]+/, "", l)
              if (substr(l, 1, length(t)) == t) n++
            }
            END { print n + 0 }' "$WS/$rel" 2>/dev/null || true)"
          ;;
        *)
          c="$(grep -F -o -e "$t" -- "$WS/$rel" 2>/dev/null | wc -l | tr -d ' ' || true)"
          ;;
      esac
      n=$((n + ${c:-0}))
    done
    [ "$n" -gt 0 ] || continue
    case "$rel" in
      plan/*/plan.md|plan/*/*/plan.md) printf '%s\t%s\timmutable\n' "$rel" "$n" ;;
      *) printf '%s\t%s\n' "$rel" "$n" ;;
    esac
  done
  return 0
}

# Architecture keys of the plugin-managed files (scripts/*, templates/*) of an
# architecture snapshot; the pretty-printed json shape puts them at 4-space
# indent.
ul_arch_managed_keys() {
  local f="$1"
  [ -f "$f" ] || return 0
  grep -E '^    "(scripts|templates)/[^"]+": \{$' "$f" 2>/dev/null | sed 's/^    "//; s/": {$//' || true
}

# Canonical heading keys of the AGENTS.md sections an architecture snapshot
# declares — the sections the plugin managed at that version, whatever
# spelling they had there. Same reading convention as ul_arch_managed_keys: the
# pretty-printed json shape puts the names at a fixed indent. Empty when the
# snapshot is absent or unreadable.
ul_arch_agents_section_keys() {
  [ -f "$1" ] || return 0
  local h
  while IFS= read -r h; do
    ul_heading_key "$h"
  done < <(awk '
    /^    "AGENTS\.md": \{$/ { in_agents = 1; next }
    in_agents && /^      "sections": \{$/ { in_sections = 1; next }
    in_sections && /^      \}/ { exit }
    in_sections && /^        "[^"]+": / { sub(/^        "/, ""); sub(/": .*$/, ""); print "## " $0 }
  ' "$1")
  return 0
}

# ---- AGENTS.md structure ----
# A "## " heading opens a section that runs through the line before the next
# "## " heading. "### " lines belong to the section they sit in, and fenced ```
# blocks are content: they are never scanned for headings.
# Sections are classed by heading key:
#   user-owned        the three sections the workspace fills in itself
#   state             the mode / edition blocks — workspace or init state,
#                     never compared with the asset's wording
#   managed           every other heading key the canonical asset also has
#   workspace-owned   everything else: custom sections, and plugin sections a
#                     release removed
# Only managed text is ever compared with, or replaced by, the asset's text.
readonly UL_AGENTS_MODE_HEADING="## agentspace mode"
readonly UL_AGENTS_EDITION_HEADING="## agentspace edition"
# Inside a managed section, the line that precedes the workspace lines an
# update kept: it is never baseline text, and it is emitted once per section.
readonly UL_AGENTS_ADD_MARKER="<!-- workspace additions kept by the update -->"

# Canonical key of a "## " heading line. A plugin section and a user-owned
# section each carry the spelling of the pre-English asset and the shipping
# English one; both give the same key, so a renamed heading still pairs with its
# former body, and workspace additions under the old heading land in the section
# the plugin renamed. Every other heading is its own key. The older spellings
# are bytes an existing AGENTS.md contains — they are matched, never emitted.
ul_heading_key() {
  local h="$1"
  h="${h%"${h##*[![:space:]]}"}"
  case "$h" in
    "## 项目简介") h="## Project Overview" ;;
    "## 根仓库简介") h="## Host Repositories" ;;
    "## 关键代码仓库") h="## Registered Code Repositories" ;;
    "## 结构") h="## Layout" ;;
    "## 模块: what / when / how") h="## Modules" ;;
    "## 读取规则") h="## Reading Rules" ;;
    "## 纪律") h="## Discipline" ;;
    "## 用户规则") h="## User Rules" ;;
  esac
  printf '%s\n' "$h"
}

ul_user_owned_key() {
  case "$1" in
    "## Project Overview"|"## Host Repositories"|"## User Rules") return 0 ;;
  esac
  return 1
}

ul_state_key() {
  case "$1" in
    "## agentspace mode"|"## agentspace edition") return 0 ;;
  esac
  return 1
}

# 0 when <key> is plugin-managed: a heading key of <keys> (one per line) that
# is neither user-owned nor a state block.
ul_key_managed() {
  ul_user_owned_key "$1" && return 1
  ul_state_key "$1" && return 1
  printf '%s\n' "$2" | grep -Fqx -- "$1"
}

# lineno<TAB>heading of every "## " heading outside fenced blocks (``` and
# ~~~ are both fence openers).
ul_md_headings() {
  [ -f "$1" ] || return 0
  awk '
    /^[ \t]*(```|~~~)/ { fence = !fence; next }
    !fence && /^## / { print NR "\t" $0 }
  ' "$1"
}

# 0 when every fenced block of <file> is closed: an unclosed fence would hide
# every heading after it, and with them every section boundary. ``` and ~~~
# fence independently — each must come in pairs on its own.
ul_md_fences_closed() {
  [ -f "$1" ] || return 1
  local n1 n2
  n1="$(grep -c '^[[:space:]]*```' "$1" 2>/dev/null || true)"
  n2="$(grep -c '^[[:space:]]*~~~' "$1" 2>/dev/null || true)"
  [ $(( ${n1:-0} % 2 )) -eq 0 ] && [ $(( ${n2:-0} % 2 )) -eq 0 ]
}

# Section of <file> opened by the exact heading line <heading>: the heading
# through the line before the next "## " heading. Empty when absent.
ul_md_section() {
  local file="$1"
  [ -f "$file" ] || return 0
  UL_H="$2" awk '
    /^[ \t]*(```|~~~)/ { if (ins) print; fence = !fence; next }
    fence { if (ins) print; next }
    !ins && $0 == ENVIRON["UL_H"] { ins = 1; print; next }
    ins && /^## / { exit }
    ins { print }
  ' "$file"
}

# Section of <file> whose heading key is <key> (the first one with that key).
ul_md_section_by_key() {
  local file="$1" key="$2" h
  while IFS=$'\t' read -r _n h; do
    [ -n "$h" ] || continue
    if [ "$(ul_heading_key "$h")" = "$key" ]; then
      ul_md_section "$file" "$h"
      return 0
    fi
  done < <(ul_md_headings "$file")
  return 0
}

# Body of the section of <file> whose heading key is <key> — the heading line
# excluded. Trailing blank lines are not part of the body: the last section of
# a file loses them to the single trailing newline.
ul_md_body_by_key() {
  local sec
  sec="$(ul_md_section_by_key "$1" "$2")"
  [ -n "$sec" ] || return 0
  printf '%s\n' "$sec" | awk 'NR > 1'
}

# A stream with the blank lines at both ends left out.
ul_trim_blanks() {
  awk '{ l[NR] = $0 } END { a = 1; b = NR; while (a <= b && l[a] ~ /^[[:space:]]*$/) a++; while (b >= a && l[b] ~ /^[[:space:]]*$/) b--; for (i = a; i <= b; i++) print l[i] }'
}

# A stream without its HTML comment blocks: from a line that opens one (<!--
# before any other text) through the line that closes it, inclusive.
ul_strip_comment_blocks() {
  awk '
    !inc && /^[[:space:]]*<!--/ { inc = ($0 !~ /-->/); next }
    inc { inc = ($0 !~ /-->/); next }
    { print }
  '
}

# The workspace's own lines of the user-owned section <key> of <file>: its body
# without the plugin's text for that section and without the blank line that
# follows each removed run. Plugin text is a non-blank line that any of the
# <known> files (the asset, the baselines) holds in the same section, or a
# whole HTML comment block whose opening line one of them opens there — a
# placeholder reworded by a later release is still the plugin's, never half
# of it left behind. Blank lines at both ends are left out; the comparison
# ignores a trailing CR. Without a known file that has the section, the whole
# body is the workspace's.
# Usage: ul_agents_own_lines <file> <key> <scratch-dir> [known-file...]
ul_agents_own_lines() {
  local file="$1" key="$2" d="$3" k body known
  shift 3
  body="$(mktemp "$d/own-body.XXXXXX")" || as_die "ul_agents_own_lines: mktemp failed in $d"
  known="$(mktemp "$d/own-known.XXXXXX")" || { rm -f "$body"; as_die "ul_agents_own_lines: mktemp failed in $d"; }
  ul_md_body_by_key "$file" "$key" > "$body"
  for k in "$@"; do
    [ -f "$k" ] || continue
    ul_md_body_by_key "$k" "$key" >> "$known"
  done
  if [ -s "$known" ]; then
    awk '
      NR == FNR {
        line = $0; sub(/\r$/, "", line)
        if (line ~ /^[ \t]*$/) next
        k[line] = 1
        if (!kinc && line ~ /^[ \t]*<!--/) { o[line] = 1; kinc = (line !~ /-->/); next }
        if (kinc && line ~ /-->/) kinc = 0
        next
      }
      {
        line = $0; sub(/\r$/, "", line)
        if (inblock) {
          if (line ~ /-->/) inblock = 0
          if (dropblock) { removed = 1; next }
          print; next
        }
        if (line ~ /^[ \t]*<!--/) {
          inblock = (line !~ /-->/)
          if ((line in k) || (line in o)) { dropblock = 1; removed = 1; next }
          dropblock = 0
          print; next
        }
        if (line in k) { removed = 1; next }
        if (removed && line ~ /^[ \t]*$/) { removed = 0; next }
        removed = 0
        print
      }
    ' "$known" "$body"
  else
    cat "$body"
  fi | ul_trim_blanks
  rm -f "$body" "$known"
  return 0
}

# Edition of an AGENTS.md file: the first non-blank line of its edition block
# ("light"), empty when the file carries no block — the full edition.
ul_agents_edition() {
  local body
  body="$(ul_md_body_by_key "$1" "$UL_AGENTS_EDITION_HEADING")"
  [ -n "$body" ] || return 0
  printf '%s\n' "$body" | awk 'NF { print; exit }'
  return 0
}

# Heading line of the first heading in <headings-file> (ul_md_headings output)
# whose key is <key>. Empty when absent.
ul_md_heading_by_key() {
  local h
  while IFS=$'\t' read -r _n h; do
    [ -n "$h" ] || continue
    if [ "$(ul_heading_key "$h")" = "$2" ]; then
      printf '%s\n' "$h"
      return 0
    fi
  done < "$1"
  return 0
}

# Heading keys of the canonical asset AGENTS.md, unique, one per line.
ul_asset_heading_keys() {
  ul_md_headings "$ASSETS/AGENTS.md" | while IFS=$'\t' read -r _n h; do
    [ -n "$h" ] || continue
    ul_heading_key "$h"
  done | sort -u
}

# Line numbers of the "## " headings of <file> that are not plugin-managed —
# user-owned, state, or unknown to the canonical asset: the sections a
# comparison with the asset must leave out.
ul_md_unmanaged_linenos() {
  local f="$1" keys n h
  keys="$(ul_asset_heading_keys)"
  while IFS=$'\t' read -r n h; do
    [ -n "$h" ] || continue
    if ul_key_managed "$(ul_heading_key "$h")" "$keys"; then continue; fi
    printf '%s\n' "$n"
  done < <(ul_md_headings "$f")
  return 0
}

# The plugin-managed text of an AGENTS.md file: its preamble and its managed
# sections, HTML comments stripped, blank lines and the additions marker
# dropped — the form two files are compared in.
ul_md_managed_lines() {
  [ -f "$1" ] || return 0
  UL_SKIP="$2" UL_ADD="$UL_AGENTS_ADD_MARKER" awk '
    function strip(line,   out) {
      out = ""
      while (1) {
        if (inc) {
          if (match(line, /-->/)) { line = substr(line, RSTART + 3); inc = 0; continue }
          return out
        }
        if (!match(line, /<!--/)) return out line
        out = out substr(line, 1, RSTART - 1)
        line = substr(line, RSTART + 4)
        inc = 1
      }
    }
    BEGIN {
      m = split(ENVIRON["UL_SKIP"], a, "\n")
      for (i = 1; i <= m; i++) if (a[i] != "") skip[a[i] + 0] = 1
    }
    /^[ \t]*(```|~~~)/ { fence = !fence; next }
    /^## / && !fence { drop = (NR in skip); if (!drop) print; next }
    drop { next }
    {
      line = strip($0)
      if (line == ENVIRON["UL_ADD"]) next
      gsub(/^[ \t\r]+|[ \t\r]+$/, "", line)
      if (line != "") print line
    }
  ' "$1"
}

# Lines of the plugin-managed text of <workspace-agents-md> that the canonical
# asset does not have. <scratch> is a directory two files are compared in.
ul_agents_drift() {
  ul_md_managed_lines "$1" "$(ul_md_unmanaged_linenos "$1")" > "$2/drift.workspace"
  ul_md_managed_lines "$ASSETS/AGENTS.md" "$(ul_md_unmanaged_linenos "$ASSETS/AGENTS.md")" > "$2/drift.asset"
  diff "$2/drift.workspace" "$2/drift.asset" 2>/dev/null | sed -n 's/^< //p' || true
  return 0
}

# Every line of <file> outside the "## " sections whose heading line numbers
# are listed in <skip> (one per line).
ul_md_outside_sections() {
  [ -f "$1" ] || return 0
  UL_SKIP="$2" awk '
    BEGIN {
      m = split(ENVIRON["UL_SKIP"], a, "\n")
      for (i = 1; i <= m; i++) if (a[i] != "") skip[a[i] + 0] = 1
    }
    /^[ \t]*(```|~~~)/ { fence = !fence }
    /^## / && !fence { drop = (NR in skip) }
    drop { next }
    { print }
  ' "$1"
}
