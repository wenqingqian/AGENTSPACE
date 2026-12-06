#!/usr/bin/env bash
# AGENTSPACE shared function library. Sourced by sibling scripts, not run directly.
# Convention: AS_ROOT = AGENTSPACE workspace root (parent of this scripts/ directory).

AS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Resolve symlinks to physical path (cd -P + pwd -P)
AS_ROOT="$(cd -P "$AS_LIB_DIR/.." && pwd -P)"

# ---- Runtime environment gate (fail fast, one clear message) ----
# The scripts need bash >= 3.1 (scalar +=) and the core POSIX toolchain; the
# macOS system bash is 3.2, Linux ships 4.x+. A cryptic mid-script error on an
# old bash / missing tool is worse than this upfront gate.
if [ "${BASH_VERSINFO[0]:-0}" -lt 3 ] || { [ "${BASH_VERSINFO[0]:-0}" -eq 3 ] && [ "${BASH_VERSINFO[1]:-0}" -lt 1 ]; }; then
  printf 'error: AGENTSPACE scripts need bash >= 3.1 (found %s) — upgrade bash and re-run.\n' "${BASH_VERSION:-unknown}" >&2
  exit 1
fi
for _as_cmd in grep awk sed find date tr mkdir mktemp git head du; do
  if ! command -v "$_as_cmd" >/dev/null 2>&1; then
    printf 'error: required command not found: %s (AGENTSPACE scripts need the core POSIX toolchain)\n' "$_as_cmd" >&2
    exit 1
  fi
done
unset _as_cmd

# Deterministic byte behavior for mixed CJK/ASCII content: under the ambient
# locale, regex character classes ([a-z]) and sort collation vary by system.
# LC_ALL=C fixes byte-exact semantics; CJK bytes pass through untouched, so
# display and content are unaffected.
export LC_ALL=C

# ---- Table section headings / status marker constants ----
# These MUST match the actual markdown headings in deployed workspace files.
readonly SEC_TODO="Todo"
readonly SEC_DONE="Done (last 10)"
readonly SEC_PROGRESS="In progress"
readonly SEC_RECENT="Recently done (last 10)"
readonly SEC_RELATED="Related iterations"
readonly SEC_REGISTERED="Registered modules"
# The heading a workspace initialized before v1.7.4 carries. Helpers that
# write or read the registry resolve the section that is actually present, so
# an update can retire/register a kept module before the schema rename runs.
readonly SEC_REGISTERED_LEGACY="已注册模块"
readonly SEC_HANDOFF="Handoffs"
readonly SEC_EXP_DOING="Doing"
# Base plans (direction anchors) live in plan/base/ and register in the Base
# section of plan.md + plan/index.md — same section name in both files.
readonly SEC_BASE="Base plans"
readonly STATUS_TODO="> Status: todo"
readonly STATUS_PROGRESS="> Status: in progress"
readonly STATUS_EXP_DOING="> Status: doing"
# Staleness threshold for handoff [11] / status summary (days unconsumed
# before a handoff is flagged stale). Single source — doctor.sh and status.sh
# both use it (find -mtime +$((STALE_DAYS-1)) = strictly more than STALE_DAYS-1
# whole days = 7 days or more).
readonly STALE_DAYS="7"
# Large-file threshold for the standalone whitelist (bytes): external refs at
# or above this size are auto-whitelisted (copying them is unrealistic — e.g.
# datasets); smaller external refs must be integrated or explicitly exempted
# by the user (mode.sh / doctor.sh [13]).
readonly WHITELIST_LARGE_BYTES="1073741824"
# ---- Lock knobs (lib.sh mkdir spinlock; see as_lock) ----
# Acquire-wait ceiling (seconds): the critical sections are sub-second, so a
# live holder outlasting this bound is a stuck writer — the waiter reports
# the holder pid and exits non-zero instead of spinning forever. Stale-lock
# takeover is never subject to this bound. Pre-settable in the environment
# (a short value makes the bound testable); a non-numeric value falls back
# to the default.
AS_LOCK_TIMEOUT_SECONDS="${AS_LOCK_TIMEOUT_SECONDS:-120}"
case "$AS_LOCK_TIMEOUT_SECONDS" in ''|*[!0-9]*) AS_LOCK_TIMEOUT_SECONDS="120" ;; esac
readonly AS_LOCK_TIMEOUT_SECONDS
# Second-level stale grace (hours) for parseable-pid locks: pid liveness
# alone cannot catch pid reuse — a dead owner's pid may be recycled by an
# unrelated process, so `ps` would report a live holder forever. The lock's
# mtime equals its acquisition time (the pid file is written once, never
# refreshed during a hold), so a lock outliving this bound is stale even
# when the pid answers. Pre-settable in the environment, same rules as
# AS_LOCK_TIMEOUT_SECONDS.
AS_LOCK_STALE_HOURS="${AS_LOCK_STALE_HOURS:-6}"
case "$AS_LOCK_STALE_HOURS" in ''|*[!0-9]*) AS_LOCK_STALE_HOURS="6" ;; esac
readonly AS_LOCK_STALE_HOURS
# ---- Placeholder constants (must match template comments exactly; doctor [5] checks drift) ----
# Fill-state gates do NOT key on these since v1.5.1: a filled section keeps its
# guidance comments, so gates test section content via as_section_filled. The
# constants remain as the doctor [5] template-drift anchors.
# Template-drift anchor for doctor [5] only (gates use as_section_filled since v1.5.1). Template: iteration-readme.md "Result"
readonly RESULT_PH_ITER="<!-- metrics / conclusion; required before closing the iteration -->"
# Template-drift anchor for doctor [5] only (gates use as_section_filled since v1.5.1). Template: plan.md "Result" (first line of 2-line comment)
readonly RESULT_PH_PLAN="<!-- Fill in when done: one-line conclusion"
# Warning: doctor flags in-progress readmes while present. Template: iteration-readme.md "Current state · next steps"
readonly RESUME_PH_ITER="<!-- session-resume block:"
# Template-drift anchor for doctor [5] only (gates use as_section_filled since v1.5.1). Template: exp-manual.md "Result"
readonly RESULT_PH_EXP="<!-- one-line conclusion; required before closing the exp -->"
# Gate: activate-base-plan refuses while present — a base plan cannot be
# frozen as an empty skeleton. Template: base-plan.md "Direction" section.
readonly BASE_PH_DIR="<!-- Direction: what direction this baseline anchors"
# The same placeholder as a pre-v1.7.4 draft carries it. plan/base/ is never
# rewritten by the schema migration (active files are immutable), so a draft
# created before that release keeps the old spelling; the activation gate must
# still refuse it. Matched, never emitted (plain variable: the constants
# contract covers the shipped schema only).
BASE_PH_DIR_LEGACY="<!-- 方向: 这个基准锚定什么方向"

as_die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Workspace edition from the light init's `## agentspace edition` block;
# empty for a full workspace (the block is only written by init-light).
as_workspace_edition() {
  local e
  e="$(awk '/^## agentspace edition[[:space:]]*$/{f=1;next} f&&NF{print;exit}' "$AS_ROOT/AGENTS.md" 2>/dev/null | head -1 || true)"
  printf '%s\n' "$e"
}

# Light-workspace guard: module-bound transition scripts call this before any
# read or mutation so a workspace initialized by /agentspace-init-light (plan
# module only) gets one actionable refusal instead of an awk "section not
# found" from the absent entry file. The edition block is authoritative: a
# hand-created directory must not turn a light workspace into a full one, but
# the official expand-light copy (the full module set present) is accepted
# while its AGENTS.md sync is still pending. Idempotent with the update
# expansion flow: the refusal names the exact command that creates the
# missing module files.
as_require_module() {
  local entry="$1" name="$2" edition
  edition="$(as_workspace_edition)"
  if [ "$edition" = light ]; then
    if ! { [ -f "$AS_ROOT/iterations.md" ] && [ -f "$AS_ROOT/exp.md" ] \
           && [ -f "$AS_ROOT/notes.md" ] && [ -d "$AS_ROOT/handoff" ]; }; then
      as_die "$name module is not available in a light workspace (plan module only); run /agentspace-update to expand to the full workspace first"
    fi
  fi
  [ -e "$AS_ROOT/$entry" ] || as_die "$name module is not initialized in this workspace (light init — plan module only); run /agentspace-update to expand to the full workspace first"
}

# Atomic replace: mv is same-filesystem ($AS_TMPDIR lives in $AS_ROOT) and
# atomic, so a crash cannot truncate the target mid-write. mktemp creates
# 0600 — copy the target's mode onto the tmp first so permissions are kept.
as_atomic_write() {
  local file="$1" tmp="$2"
  if [ -e "$file" ]; then
    chmod "$(stat -f '%Lp' "$file" 2>/dev/null || stat -c '%a' "$file" 2>/dev/null || printf '644')" "$tmp" 2>/dev/null || true
  fi
  mv -f "$tmp" "$file"
}

# Host repo HEAD short sha (project root = AS_ROOT/..). Empty if host is not a git repo.
as_host_head() {
  if git -C "$AS_ROOT/.." rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$AS_ROOT/.." rev-parse --short HEAD 2>/dev/null || true
  fi
}

as_today() { date +%F; }

# ---- Workspace mode (hybrid / standalone) ----
# Single source of truth: the `## agentspace mode` block in AGENTS.md (value
# on the line after the heading; `rules` line follows in standalone mode).
# Session agents see the block when loading AGENTS.md — zero-cost mode check;
# scripts grep it; mode.sh rewrites it (scripts-only rule). A missing block
# (legacy workspace) defaults to hybrid — never an error.
as_mode() {
  local m
  m="$(awk '/^## agentspace mode[[:space:]]*$/{f=1; next} f && NF { print; exit }' "$AS_ROOT/AGENTS.md" 2>/dev/null | head -1 || true)"
  case "$m" in
    standalone) echo standalone ;;
    *) echo hybrid ;;
  esac
}

# ---- External-dependency whitelist (.agentspace-whitelist) ----
# Entries: relative-to-project-root paths (no leading /) or absolute paths
# (leading /); files or directories — a directory entry covers everything
# under it (`path == entry` or `path` starts with `entry/`). `#` comments.
# Entries are normalized on read/write: `./` prefix stripped, single trailing
# `/` stripped (shell-completion spelling) — a bare `/` is kept.
as_whitelist_norm() {
  local e="$1"
  case "$e" in
    ./*) e="${e#./}" ;;
  esac
  case "$e" in
    /) ;;
    */) e="${e%/}" ;;
  esac
  printf '%s' "$e"
}

# as_whitelisted <abs-path>: canonicalize the path (resolves symlinked
# prefixes like /tmp → /private/tmp; dangling refs keep their raw spelling so
# doctor can report "target missing"), normalize project-internal paths to
# project-root-relative, then match entries (equal or dir-prefix).
as_whitelisted() {
  local p="$1" base entry
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  if [ -e "$p" ]; then
    local canon
    canon="$(cd -P "$(dirname "$p")" 2>/dev/null && pwd -P)/$(basename "$p")" || canon="$p"
    p="$canon"
  fi
  case "$p" in
    "$base"/*) p="${p#"$base"/}" ;;
  esac
  [ -f "$AS_ROOT/.agentspace-whitelist" ] || return 1
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    case "$entry" in \#*) continue ;; esac
    entry="$(as_whitelist_norm "$entry")"
    [ -n "$entry" ] || continue
    if [ "$p" = "$entry" ] || [ "${p#"$entry"/}" != "$p" ]; then
      return 0
    fi
  done < "$AS_ROOT/.agentspace-whitelist"
  return 1
}

# Whitelist entry add/remove (atomic; ENVIRON for the entry — no -v unescape
# hazard). Project-internal paths normalize to project-root-relative.
add_whitelist_entry() {
  local entry="$1" tmp base covered
  [ -n "$entry" ] || return 1
  # Input normalization: /tmp spelling → /private/tmp, same as as_whitelisted/as_external_refs —
  # otherwise the entry is stored under an unnormalized spelling and can never match
  if [ -e "$entry" ]; then
    local canon
    canon="$(cd -P "$(dirname "$entry")" 2>/dev/null && pwd -P)/$(basename "$entry")" || canon="$entry"
    entry="$canon"
  fi
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  case "$entry" in
    "$base"/*) entry="${entry#"$base"/}" ;;
  esac
  entry="$(as_whitelist_norm "$entry")"
  # a directory entry already covers it → say so, don't add (exact-line dedupe stays silently idempotent)
  covered="$(as_whitelist_covering "$entry")"
  if [ -n "$covered" ] && [ "$covered" != "$entry" ]; then
    printf '  already covered by whitelist entry: %s\n' "$covered"
    return 0
  fi
  if grep -Fqx "$entry" "$AS_ROOT/.agentspace-whitelist" 2>/dev/null; then
    return 0
  fi
  [ -n "${AS_TMPDIR:-}" ] || as_die "add_whitelist_entry: as_lock required"
  # Guard against a silent entry drop: a failed cat on an unreadable whitelist
  # would leave a tmp with only the new entry and as_atomic_write would
  # replace the whitelist, losing every existing entry.
  if [ -f "$AS_ROOT/.agentspace-whitelist" ] && [ ! -r "$AS_ROOT/.agentspace-whitelist" ]; then
    as_die "whitelist exists but is unreadable: $AS_ROOT/.agentspace-whitelist (fix permissions)"
  fi
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  chmod 644 "$tmp"
  { cat "$AS_ROOT/.agentspace-whitelist" 2>/dev/null || true; printf '%s\n' "$entry"; } > "$tmp"
  as_atomic_write "$AS_ROOT/.agentspace-whitelist" "$tmp"
  printf '  whitelisted: %s\n' "$entry"
}

remove_whitelist_entry() {
  local entry="$1" tmp base before after
  [ -n "$entry" ] || return 1
  # input normalization (as above) — a deny spelling that differs from allow still matches
  if [ -e "$entry" ]; then
    local canon
    canon="$(cd -P "$(dirname "$entry")" 2>/dev/null && pwd -P)/$(basename "$entry")" || canon="$entry"
    entry="$canon"
  fi
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  case "$entry" in
    "$base"/*) entry="${entry#"$base"/}" ;;
  esac
  entry="$(as_whitelist_norm "$entry")"
  if [ ! -f "$AS_ROOT/.agentspace-whitelist" ]; then
    echo "  no whitelist file — nothing to remove" >&2
    return 1
  fi
  [ -n "${AS_TMPDIR:-}" ] || as_die "remove_whitelist_entry: as_lock required"
  before="$(grep -vcE '^(#.*|[[:space:]]*)$' "$AS_ROOT/.agentspace-whitelist" || true)"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  entry="$entry" awk '!/^#/ && $0 == ENVIRON["entry"] { next } { print }' "$AS_ROOT/.agentspace-whitelist" > "$tmp"
  after="$(grep -vcE '^(#.*|[[:space:]]*)$' "$tmp" || true)"
  if [ "$before" = "$after" ]; then
    rm -f "$tmp"
    printf '  not in whitelist: %s\n' "$entry"
    return 0
  fi
  as_atomic_write "$AS_ROOT/.agentspace-whitelist" "$tmp"
  printf '  removed: %s\n' "$entry"
}

# The whitelist entry covering <path> (equal or dir-prefix), if any.
as_whitelist_covering() {
  local p="$1" entry base
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  case "$p" in
    "$base"/*) p="${p#"$base"/}" ;;
  esac
  [ -f "$AS_ROOT/.agentspace-whitelist" ] || return 0
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    case "$entry" in \#*) continue ;; esac
    entry="$(as_whitelist_norm "$entry")"
    [ -n "$entry" ] || continue
    if [ "$p" = "$entry" ] || [ "${p#"$entry"/}" != "$p" ]; then
      printf '%s\n' "$entry"
      return 0
    fi
  done < "$AS_ROOT/.agentspace-whitelist"
  return 0
}

# Size in bytes: dirs → contents size (du -sk), files → stat. The standalone
# large-file grading (≥ WHITELIST_LARGE_BYTES) must see directory contents —
# a dataset dir with a 1G file inside is copy-unrealistic.
as_ref_size_bytes() {
  local p="$1"
  if [ -d "$p" ]; then
    du -sk "$p" 2>/dev/null | awk '{ print $1 * 1024 }' || printf '0'
  else
    stat -f '%z' "$p" 2>/dev/null || stat -c '%s' "$p" 2>/dev/null || printf '0'
  fi
}

# External references (standalone scan, minor face): symlinks under the
# workspace resolving OUTSIDE AS_ROOT, plus absolute path tokens in the
# registration tables' designated columns (data.md source/link, utils.md
# usage/link, register.md entry). Outputs canonicalized absolute paths
# (symlinked prefixes like /tmp → /private/tmp resolved; dangling refs keep
# their raw spelling), internal paths dropped, deduped. The major face
# (whole-file path grep) lives in the /agentspace-doctor --major skill flow.
as_external_refs() {
  local esc base
  esc="$(printf '\037')"
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  {
    # 1) symlinks — relative targets joined to the link's dir (cd -P resolves
    #    ..), then canonicalized by the shared post-filter
    find "$AS_ROOT" \( -path "$AS_ROOT/.git" -o -path "$AS_ROOT/.scripts.lock" -o -path "$AS_ROOT/.scripts-tmp.*" -o -path "$AS_ROOT/exp/exp_data" -o -path "$AS_ROOT/data" -o -path "$AS_ROOT/iterations/iteration_*/data" \) -prune -o -type l -print 2>/dev/null \
      | while IFS= read -r l; do
          t="$(readlink "$l" 2>/dev/null || true)"
          [ -n "$t" ] || continue
          case "$t" in
            /*) ;;
            *) t="$(cd -P "$(dirname "$l")/$(dirname "$t")" 2>/dev/null && pwd -P)/$(basename "$t")" || continue ;;
          esac
          printf '%s\n' "$t"
        done
    # 2) registration columns — token extraction, internal-path filter via
    #    ROOT (ENVIRON; canonicalized spelling), /tmp-style prefixes are
    #    canonicalized by the shared post-filter
    for f in data.md utils.md register.md; do
      [ -f "$AS_ROOT/$f" ] || continue
      sed "s/\\\\|/$esc/g" "$AS_ROOT/$f" 2>/dev/null | ROOT="$AS_ROOT" awk -v esc="$esc" -v fname="$f" '
        function scan(s) {
          gsub(/[a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^ )]+/, "", s)   # URL scheme stripped whole (a downloaded-from https://… is not a path)
          while (match(s, /(^|[ \/([:space:]])(\/[^ )]+)/)) {
            t = substr(s, RSTART + 1, RLENGTH - 1)
            gsub(/[)\]>,;:]$/, "", t)
            if (t != "" && t ~ /^\//) print t
            s = substr(s, RSTART + RLENGTH)
          }
        }
        /^\| / {
          gsub(esc, "\\|", $0)
          n = split($0, a, "|")
          # split keeps the leading empty field: a[1]=""; data.md data columns: dataset=a[2] description=a[3] source=a[4] link=a[5]
          if (fname == "data.md") scan(a[4] " " a[5])
          else if (fname == "utils.md") scan(a[5] " " a[6])   # usage=a[5] link=a[6]
          else if (fname == "register.md") scan(a[4])         # entry=a[4]
        }
      '
    done
  } 2>/dev/null | while IFS= read -r p; do
    # shared post-filter: canonicalize existing paths (resolves symlinked
    # prefixes), drop internal ones, keep dangling refs raw (doctor reports
    # them as target missing)
    if [ -e "$p" ]; then
      local canon
      canon="$(cd -P "$(dirname "$p")" 2>/dev/null && pwd -P)/$(basename "$p")" || canon="$p"
      p="$canon"
    fi
    case "$p" in
      "$AS_ROOT"/* | "$AS_ROOT") continue ;;
    esac
    printf '%s\n' "$p"
  done | sort -u || true
}

# Symlinks under the gitignored data trees whose target is absolute. They are
# runtime data links, not external dependencies: as_external_refs prunes these
# trees, and doctor --data-links reports them as a data-hygiene hint.
as_data_links() {
  local d l t
  for d in "$AS_ROOT/exp/exp_data" "$AS_ROOT/data" "$AS_ROOT"/iterations/iteration_*/data; do
    [ -d "$d" ] || continue
    find "$d" -type l 2>/dev/null | while IFS= read -r l; do
      t="$(readlink "$l" 2>/dev/null || true)"
      case "$t" in
        /*) printf '%s\t%s\n' "$l" "$t" ;;
      esac
    done
  done | sort
}

# ---- Key code-repo registry (.agentspace-repos) + commit discipline ----
# One repo per line: repos inside the project root are stored root-relative,
# external repos absolute; spelling is physical (cd -P) and git-toplevel
# normalized at write time. `#` comments. Written ONLY by scripts/repos.sh;
# consumed by commit-check.sh (gate), doctor.sh ([14]/[15]) and status.sh.
# Message AND content ban — canonical bookkeeping-id forms only (the workspace
# idiom, AGENTS.md cross-reference rule): canonical ids are as_norm_id %04d zero-padded, so
# the leading 0 anchors the match and spares natural text like
# "test plan: 3 phases" and year mentions like "roadmap plan: 2026". Ids past
# 0999 (no leading zero) and non-canonical variants (plan_0013, "iteration 3") are the
# agent semantic layer's job, not the script's. Since v0.6.4 the SAME pair
# bans ids on ADDED diff lines (code comments, string literals) — an id that
# may not be said in the message may not be smuggled in through content;
# both sides share as_diff_added_hits so they cannot drift. Single source for
# commit-check.sh and doctor [15] — the pre-commit gate and the ex-post audit
# must never drift apart. [15] is the report-only subset: only the hard block rules,
# message and content each report their first hit line; WARN level (data extensions / output dirs) belongs to the agent semantic layer and is not part of this ex-post scan.
readonly COMMIT_BAN_PLAN_RE="plan:[[:space:]]*0[0-9]{3,}"
readonly COMMIT_BAN_ITER_RE="iteration_0[0-9]{3,}"
# exp ids are the canonical exp_0NNN form (same leading-0 anchor); no exp candidate
# regex exists by design — the exp word tight against digits matches common prose
# ("exp 3") and every false candidate costs agent adjudication on every commit.
readonly COMMIT_BAN_EXP_RE="exp_0[0-9]{3,}"
# Base-plan ids are the canonical base:0NNN form (same leading-0 anchor as the
# plan: colon form). Base plans are ledger-side direction anchors — they never
# belong in key-repo commit text, same rationale as plan:/iteration_/exp_.
readonly COMMIT_BAN_BASE_RE="base:[[:space:]]*0[0-9]{3,}"
# Dash form `plan-NNNN` — the lane branch-name shape (agentspace-parallel). It
# never belongs in commit TEXT (absorb messages included); the branch name
# itself is a ref, not text, and stays legal. Report-only heuristic in doctor
# [15]'s parallel audit: armed only with parallel-flow evidence (plan-*
# branches present or the scanned path being a linked worktree), so repos on a
# conventional merge workflow stay silent. Same leading-zero anchor as the
# colon form — natural text like "roadmap plan-2026" is spared.
readonly COMMIT_BAN_PLAN_DASH_RE="plan-0[0-9]{3,}"
# ---- Wide-net candidate layer (report-only — candidates never affect any
# exit code) ----
# The canonical ban pair above is deliberately narrow (leading-0 anchor, one
# separator shape): zero false positives, but variant spellings (`plan-12`,
# `plan_12`, "plan 13", `ITERATION_34`, `iteration:34`, ids past 0999 like
# `plan:1234`) escape it entirely. The candidate layer nets wider: plan/
# iteration word + any separator (- _ : space, or none) + digits,
# case-insensitive. English phrases like "plan 2 phases" or "roadmap plan
# 2026" land here TOO — by design: a candidate is printed for explicit agent
# adjudication (release with a stated reason, or rewrite); the script never
# decides. The shape stays "word tight against digits" — a left word boundary
# (`^` or non-alnum/underscore) plus a separator class — so isolated words
# ("plan", "iteration") and mid-word fragments ("replan 3", preceded by a
# letter) never match. Dedup is positional: a line already matching the
# canonical ban pair is owned by the ban scan and is never re-listed as a
# candidate (as_diff_added_candidates enforces it on the diff side;
# commit-check.sh on the message side). Same two scan surfaces as the ban
# layer (whole message + staged-diff ADDED lines), so the pre-commit gate and
# any future auditor cannot drift apart. Dash-form note: COMMIT_BAN_PLAN_DASH_RE
# is a doctor report-only heuristic, NOT a commit-check hard rule — `plan-0013`
# in commit text therefore surfaces here as a candidate, not a block.
readonly COMMIT_CANDIDATE_PLAN_RE="(^|[^[:alnum:]_])plan[[:space:]_:-]*[0-9]"
readonly COMMIT_CANDIDATE_ITER_RE="(^|[^[:alnum:]_])iteration[[:space:]_:-]*[0-9]"
# Staged-file hard blocks: workspace paths, experiment-output signatures
# (top-level dirs / tfevents basename), and any single blob at/above
# COMMIT_BLOCK_BYTES. Warn level: data extensions at/above COMMIT_WARN_BYTES
# and top-level output dirs — judgment deferred to the agent layer.
readonly COMMIT_BLOCK_BYTES="52428800"    # 50MB (GitHub's own warning line)
readonly COMMIT_WARN_BYTES="102400"       # 100KB
readonly COMMIT_SIG_DIRS="wandb mlruns lightning_logs"
readonly COMMIT_OUT_DIRS="runs outputs checkpoints logs results exps experiments"
readonly COMMIT_DATA_EXTS="npy npz pt pth ckpt h5 hdf5 parquet safetensors onnx log"
readonly COMMIT_AUDIT_N="20"              # doctor [15]: commits scanned per repo
readonly COMMIT_HOT_DAYS="7"              # doctor [14]: recently-active window
readonly COMMIT_SIZE_CHECK_MAX="2000"     # doctor [15]: per-commit path cap — above it the per-file size check is skipped (cost bound)
readonly COMMIT_EXCERPT_CAP="80"          # content hit report: excerpt chars kept per line
readonly COMMIT_FILE_HITS_CAP="5"         # gate: content hits listed per file, then one "+N more" tail
readonly COMMIT_AUDIT_LINE_MAX="100000"   # doctor [15]: added-lines budget per commit — content scan truncates past it (cost bound)
readonly STATUS_REPO_COMMITS="3"          # status code commits: commits shown per repo
# Blank-title check — the one deterministic commit-text quality rule: a title
# that says nothing (empty or whitespace-only first line) is never legitimate.
# Everything else about commit-text quality (convention conformance, relevance
# to the diff) is the agent semantic layer's judgment (agentspace-code-clean
# skill rubric). Single source for commit-check.sh (block) and doctor [15] (warn).
as_msg_title_blank() {
  local t
  t="$(printf '%s' "$1" | head -1 2>/dev/null || true)"
  [ -z "$t" ] || [ -z "${t//[[:space:]]/}" ]
}

# Unified-diff added-line matcher — the single content-side detector shared by
# the pre-commit gate (commit-check.sh: staged diff) and the ex-post audit
# (doctor.sh [15]: committed patches). Reads a `git diff`/`git show` `-U0`
# stream on stdin; for every ADDED line matching the ban regexes it emits
#   <path> TAB <new-file line no> TAB <excerpt, AS_EXCERPT_CAP chars>
# plus one `<path> TAB -more TAB +N …` tail per file past AS_FILE_HITS_CAP
# hits, and a `TAB -budget TAB …` line when the AS_LINE_MAX added-line budget
# (doctor cost bound) truncates the scan. Knobs arrive via ENVIRON (never
# awk -v — pattern discipline #1); matching lowercases both sides (BSD awk has
# no IGNORECASE). Deletions, context, binary files and pure renames emit
# nothing by construction: only '+' content lines are tested. One stream, one
# awk — no per-file forks (the fork-per-path cost shape is why doctor caps
# per-file checks at COMMIT_SIZE_CHECK_MAX). Hunk counting (remaining new-side
# lines from the @@ header) disambiguates a real `+++ b/<path>` header from an
# ADDED line whose text starts with `++ ` — a spoofed header inside a hunk is
# scanned as content, never eaten as a file switch. The counting is exact only
# because all call sites use -U0 (no context lines); a future -U<n> call site
# must revisit it.
as_diff_added_hits() {
  (
    export AS_BAN_RE="${AS_BAN_RE:-$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE}"
    export AS_EXCERPT_CAP="${AS_EXCERPT_CAP:-$COMMIT_EXCERPT_CAP}"
    export AS_FILE_HITS_CAP="${AS_FILE_HITS_CAP:-$COMMIT_FILE_HITS_CAP}"
    export AS_LINE_MAX="${AS_LINE_MAX:-0}"
    awk '
      function flush_more() {
        if (pending > 0) { printf "%s\t-more\t+%d more hit(s) suppressed\n", f, pending; pending = 0 }
      }
      function body(line) {
        if (rem_new > 0) rem_new--
        added++
        if (lmax > 0 && added > lmax) {
          if (!budget_note) { printf "%s\t-budget\tadded-line budget (%d) reached — scan truncated\n", f, lmax; budget_note = 1 }
          pending = 0; exit 0
        }
        if (tolower(line) ~ re) {
          fhits++
          if (fcap > 0 && fhits > fcap) { pending++; lineno++; return }
          printf "%s\t%d\t%s\n", f, lineno, substr(line, 1, ecap)
        }
        lineno++
      }
      BEGIN { re = tolower(ENVIRON["AS_BAN_RE"]); ecap = ENVIRON["AS_EXCERPT_CAP"] + 0
              fcap = ENVIRON["AS_FILE_HITS_CAP"] + 0; lmax = ENVIRON["AS_LINE_MAX"] + 0
              f = ""; fhits = 0; pending = 0; added = 0; budget_note = 0; rem_new = 0 }
      /^diff --git/  { rem_new = 0; next }
      /^index |^similarity|^dissimilarity|^rename |^copy |^old mode|^new mode|^Binary files|^\\/ { next }
      /^@@/          { if (match($0, /\+[0-9]+(,[0-9]+)? @@/)) {
                         n = substr($0, RSTART + 1, RLENGTH - 4); cnt = n
                         sub(/^[0-9]+,?/, "", cnt); sub(/,.*/, "", n)
                         lineno = n + 0; rem_new = (cnt == "" ? 1 : cnt + 0)
                       } else rem_new = 0
                       next }
      /^--- /        { next }
      /^\+\+\+ /     { if (rem_new == 0) { flush_more(); f = substr($0, 7); fhits = 0 } else body(substr($0, 2)); next }
      /^\+/          { body(substr($0, 2)); next }
      /^-/           { next }
                     { if (rem_new > 0) rem_new--; lineno++ }
      END            { flush_more() }
    ' 2>/dev/null
  )
}

# Candidate-layer twin of as_diff_added_hits: same -U0 stream contract, same
# ENVIRON knob discipline (callers pin AS_* at the call; ambient env cannot
# weaken a gate scan), same output shape (<path> TAB <line> TAB <excerpt>,
# `-more` / `-budget` tails, AS_FILE_HITS_CAP per file) — but it matches the
# WIDE COMMIT_CANDIDATE_*_RE pair and SKIPS every line already matching the
# canonical ban pair (AS_BAN_RE): a hard hit is reported once by
# as_diff_added_hits and is never re-listed as a candidate. Everything the
# function emits is a candidate for agent adjudication — the caller must keep
# it out of every blocking path (it has no exit-code voice).
as_diff_added_candidates() {
  (
    export AS_BAN_RE="${AS_BAN_RE:-$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE}"
    export AS_CAND_RE="${AS_CAND_RE:-$COMMIT_CANDIDATE_PLAN_RE|$COMMIT_CANDIDATE_ITER_RE}"
    export AS_EXCERPT_CAP="${AS_EXCERPT_CAP:-$COMMIT_EXCERPT_CAP}"
    export AS_FILE_HITS_CAP="${AS_FILE_HITS_CAP:-$COMMIT_FILE_HITS_CAP}"
    export AS_LINE_MAX="${AS_LINE_MAX:-0}"
    awk '
      function flush_more() {
        if (pending > 0) { printf "%s\t-more\t+%d more candidate(s) suppressed\n", f, pending; pending = 0 }
      }
      function body(line,   t) {
        if (rem_new > 0) rem_new--
        added++
        if (lmax > 0 && added > lmax) {
          if (!budget_note) { printf "%s\t-budget\tadded-line budget (%d) reached — scan truncated\n", f, lmax; budget_note = 1 }
          pending = 0; exit 0
        }
        t = tolower(line)
        if (t ~ ban) { lineno++; return }
        if (t ~ cand) {
          fhits++
          if (fcap > 0 && fhits > fcap) { pending++; lineno++; return }
          printf "%s\t%d\t%s\n", f, lineno, substr(line, 1, ecap)
        }
        lineno++
      }
      BEGIN { ban = tolower(ENVIRON["AS_BAN_RE"]); cand = tolower(ENVIRON["AS_CAND_RE"])
              ecap = ENVIRON["AS_EXCERPT_CAP"] + 0
              fcap = ENVIRON["AS_FILE_HITS_CAP"] + 0; lmax = ENVIRON["AS_LINE_MAX"] + 0
              f = ""; fhits = 0; pending = 0; added = 0; budget_note = 0; rem_new = 0 }
      /^diff --git/  { rem_new = 0; next }
      /^index |^similarity|^dissimilarity|^rename |^copy |^old mode|^new mode|^Binary files|^\\/ { next }
      /^@@/          { if (match($0, /\+[0-9]+(,[0-9]+)? @@/)) {
                         n = substr($0, RSTART + 1, RLENGTH - 4); cnt = n
                         sub(/^[0-9]+,?/, "", cnt); sub(/,.*/, "", n)
                         lineno = n + 0; rem_new = (cnt == "" ? 1 : cnt + 0)
                       } else rem_new = 0
                       next }
      /^--- /        { next }
      /^\+\+\+ /     { if (rem_new == 0) { flush_more(); f = substr($0, 7); fhits = 0 } else body(substr($0, 2)); next }
      /^\+/          { body(substr($0, 2)); next }
      /^-/           { next }
                     { if (rem_new > 0) rem_new--; lineno++ }
      END            { flush_more() }
    ' 2>/dev/null
  )
}

# Canonical repo root for any path: git toplevel, physical spelling (cd -P
# resolves symlinked prefixes like /tmp → /private/tmp).
# Contract: a DANGLING path (no longer existing) resolves via dirname to the
# CONTAINING repo's toplevel. Callers must
# pre-guard with `[ -d ]` / `[ -e ]` before calling; only repos.sh --remove
# may pass a dangling path, and it never falls back to git-toplevel
# resolution (parent-physicalize instead).
as_repo_canon() {
  local p="$1" top
  [ -d "$p" ] || p="$(dirname "$p")"
  [ -d "$p" ] || return 1
  top="$(git -C "$p" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || return 1
  (cd -P "$top" 2>/dev/null && pwd -P) || return 1
}

# as_repos: registered rows, one absolute path per line (root-relative rows
# joined to the physical project root). Missing file → empty, never an error.
as_repos() {
  local base line
  [ -f "$AS_ROOT/.agentspace-repos" ] || return 0
  base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
  while IFS= read -r line; do
    case "$line" in ''|\#*) continue ;; esac
    case "$line" in
      /*) printf '%s\n' "$line" ;;
      *)  printf '%s/%s\n' "$base" "$line" ;;
    esac
  done < "$AS_ROOT/.agentspace-repos"
}

# as_repo_main_worktree <path>: canonical path of the MAIN worktree of the repo
# containing <path>. Linked worktree checkouts share one git common dir and
# `git worktree list --porcelain` always lists the main worktree first. Used to
# tell a lane checkout (agentspace-parallel) apart from the main checkout:
# mainline-only audits (doctor [15] merge-commit check) and status lane dedupe
# both key off this. Prints nothing and returns 1 when not determinable.
as_repo_main_worktree() {
  local wt
  # Whole-line field: porcelain worktree paths may contain spaces — a
  # field-splitting parser ($2) would truncate them (v1.5.2 review F2).
  wt="$(git -C "$1" worktree list --porcelain 2>/dev/null | awk '/^worktree /{ sub(/^worktree /, ""); print; exit }')" || return 1
  [ -n "$wt" ] || return 1
  (cd -P "$wt" 2>/dev/null && pwd -P) || return 1
}

# as_parallel_evidence <path>: 0 when the repo containing <path> shows signs of
# the agentspace-parallel flow — plan-* branches in its namespace (lane
# branches live in the shared namespace, visible from the main checkout too)
# or <path> itself being a linked worktree. Arms doctor [15]'s parallel
# audits; without evidence a repo on a conventional merge workflow must stay
# silent (report-only red-forever noise teaches ignoring red).
as_parallel_evidence() {
  local br mw
  br="$(git -C "$1" branch --list 'plan-[0-9]*' 2>/dev/null | head -1 || true)"
  [ -n "$br" ] && return 0
  mw="$(as_repo_main_worktree "$1" 2>/dev/null || true)"
  [ -n "$mw" ] && [ "$mw" != "$1" ] && return 0
  return 1
}

# as_repo_registered <path>: 0 when the canonical toplevel containing <path>
# is an exact registry row.
as_repo_registered() {
  local canon row
  canon="$(as_repo_canon "$1")" || return 1
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    [ "$row" = "$canon" ] && return 0
  done < <(as_repos)
  return 1
}

# Host repo root (workspace nested form): toplevel of AS_ROOT's parent when it
# is a git worktree other than AS_ROOT itself. Same rule status.sh and
# close-iteration (as_host_head) apply — single-sourced here.
as_host_root() {
  local top as_p hp
  top="$(git -C "$AS_ROOT/.." rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || return 1
  as_p="$(cd -P "$AS_ROOT" && pwd -P)"
  hp="$(cd -P "$top" && pwd -P)"
  [ "$hp" != "$as_p" ] || return 1
  printf '%s\n' "$hp"
}

# as_repo_covered <abs-path>: the registered repo containing <path>, if any
# (equal or dir-prefix — the whitelist matching grammar). Registered repos are
# work OBJECTS, not external dependencies — doctor [13] exempts them from
# whitelist semantics via this.
as_repo_covered() {
  local p="$1" row
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    if [ "$p" = "$row" ] || [ "${p#"$row"/}" != "$p" ]; then
      printf '%s\n' "$row"
      return 0
    fi
  done < <(as_repos)
  return 1
}

# Table cell sanitization: | and newlines break markdown tables.
as_cell() { printf '%s' "$1" | sed 's/|/\\|/g' | tr '\n\t' '  ' | tr -d '\r'; }

# Link target relative to the index file that carries it. Index files live in
# subdirectories (plan/index.md, iterations/index.md, exp/index.md) while the
# entry views live at the workspace root; a root-relative target in a
# subdirectory index renders as plan/plan/... in a Markdown viewer.
# Usage: as_index_link <index-relative-path> <target-relative-path>
as_index_link() {
  local index_rel="$1" target_rel="$2"
  command -v python3 >/dev/null 2>&1 \
    || as_die "as_index_link needs python3 to compute a relative link"
  python3 - "$index_rel" "$target_rel" <<'PY'
import posixpath, sys
index, target = sys.argv[1], sys.argv[2]
base = posixpath.dirname(index)
print(posixpath.relpath(target, base if base else "."))
PY
}

# Registry section actually present in the file: the English contract from
# v1.7.4 on, or the pre-rename Chinese heading. The English one wins when both
# exist (doctor reports the duplicate); a missing file keeps the English name
# so the caller's normal "section missing" error is unchanged.
# Usage: as_register_section [register-file]
as_register_section() {
  local file="${1:-$AS_ROOT/register.md}"
  if [ -f "$file" ] && grep -qx '## 已注册模块' "$file" \
     && ! grep -qx '## Registered modules' "$file"; then
    printf '%s\n' "$SEC_REGISTERED_LEGACY"
  else
    printf '%s\n' "$SEC_REGISTERED"
  fi
}

# Normalize to 4-digit zero-padded id; input must be numeric.
as_norm_id() {
  [ $# -ge 1 ] || as_die "Missing id argument"
  [[ "$1" =~ ^[0-9]+$ ]] || as_die "Id must be numeric: $1"
  printf "%04d" "$((10#$1))"
}

# Numeric ids from script-managed table rows (entry view + full index).
# Union scan prevents reusing an id that only exists as an orphan table row.
as_row_ids() {
  grep -hoE '^\| *[0-9]+' "$@" 2>/dev/null | grep -oE '[0-9]+' || true
}

# Next plan index (scan plan/todo + plan/done + tables, max+1, monotonically increasing, never reused).
as_next_plan_id() {
  local max=0 f base n
  while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    n="${base%%-*}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(find "$AS_ROOT/plan/todo" "$AS_ROOT/plan/done" -maxdepth 1 \
    -name '[0-9][0-9][0-9][0-9]-*.md' -print0 2>/dev/null)
  while IFS= read -r n; do
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(as_row_ids "$AS_ROOT/plan.md" "$AS_ROOT/plan/index.md")
  printf "%04d" $((max + 1))
}

# Next iteration index (scan iterations/iteration_NNNN + tables).
as_next_iteration_id() {
  local max=0 d base n
  while IFS= read -r -d '' d; do
    base="$(basename "$d")"
    n="${base#iteration_}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(find "$AS_ROOT/iterations" -maxdepth 1 -type d \
    -name 'iteration_[0-9][0-9][0-9][0-9]*' -print0 2>/dev/null)
  while IFS= read -r n; do
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(as_row_ids "$AS_ROOT/iterations.md" "$AS_ROOT/iterations/index.md")
  printf "%04d" $((max + 1))
}

# Next experiment index (scan exp/todo + exp/doing + exp/done manuals + tables).
# Manual files carry the full exp_NNNN- prefix (the exp id also names
# exp_data/exp_NNNN/ and exp/exp_spec/exp_NNNN/, so the id must be
# self-describing outside exp/); table ID columns stay bare numeric, matching
# plan/iteration — as_row_ids reads them unchanged.
as_next_exp_id() {
  local max=0 f base n
  while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    n="${base#exp_}"
    n="${n%%-*}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(find "$AS_ROOT/exp/todo" "$AS_ROOT/exp/doing" "$AS_ROOT/exp/done" -maxdepth 1 \
    -name 'exp_[0-9][0-9][0-9][0-9]-*.md' -print0 2>/dev/null)
  while IFS= read -r n; do
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(as_row_ids "$AS_ROOT/exp.md" "$AS_ROOT/exp/index.md")
  printf "%04d" $((max + 1))
}

# Next base-plan index (scan plan/base/ manuals + Base table rows, max+1).
# Base rows carry the `base:0NNN` prefix in the ID column — deliberately
# non-numeric so as_row_ids (the plan/iteration/exp counters) never sees them:
# the base counter and the plan counter are independent number spaces sharing
# plan/index.md.
as_next_base_id() {
  local max=0 f base n
  while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    n="${base%%-*}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(find "$AS_ROOT/plan/base" -maxdepth 1 \
    -name '[0-9][0-9][0-9][0-9]-*.md' -print0 2>/dev/null)
  while IFS= read -r n; do
    n="${n#base:}"
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    (( 10#$n > max )) && max=$((10#$n))
  done < <(grep -hoE '^\| *base: *[0-9]+' "$AS_ROOT/plan.md" "$AS_ROOT/plan/index.md" 2>/dev/null | grep -oE '[0-9]+' || true)
  printf "%04d" $((max + 1))
}

# Row key for first-column matching: bare numeric plan/iteration/exp ids, or
# the canonical base-plan id form base:NNNN (zero-padded). Everything that
# matches rows by first column (as_remove_row / as_remove_row_section /
# as_row_cell) goes through here — base rows carry the prefix in the ID column
# so their ids can never collide with the plain numeric id space.
as_row_key() {
  local n
  case "$1" in
    base:*)
      n="${1#base:}"
      [[ "$n" =~ ^[0-9]+$ ]] || as_die "as_row_key: base id must be numeric: $1"
      printf 'base:%04d' "$((10#$n))"
      ;;
    *)
      [[ "$1" =~ ^[0-9]+$ ]] || as_die "as_row_key: id must be numeric: $1"
      printf '%04d' "$((10#$1))"
      ;;
  esac
}

# Title→filename slug derivation + hard contract (the title becomes a filename).
# Single source for new-plan / new-exp / new-base-plan: normalize whitespace
# (incl. \n\r\t), strip chars unsafe for markdown/filenames, then python3
# character-aware truncation (awk/cut are byte-aware on macOS and split CJK).
# PYTHONIOENCODING=utf-8 (3.6+) + PYTHONUTF8=1 (3.7+): under LC_ALL=C python
# 3.6 reads stdin as ASCII — forcing UTF-8 keeps CJK titles intact on every
# supported python. Slug contract: lowercase english words + digits + single
# hyphens; the strip set leaves CJK bytes, uppercase, underscores and most
# punctuation in place, and a title made only of stripped chars yields an
# empty slug — every such result dies here, before any file or table row is
# written. Usage: SLUG="$(as_slug_of "$TITLE" plan)" (noun labels refusals).
as_slug_of() {
  local title="$1" noun="$2" slug slug_re
  command -v python3 >/dev/null 2>&1 \
    || as_die "$noun creation needs python3 (CJK-aware title truncation) — install it or create the $noun manually"
  slug="$(printf '%s' "$title" | tr '\n\r\t' '   ' | tr -s ' ' | tr ' ' '-' | tr -d '/\\?*":<>|()[]#!' | PYTHONIOENCODING=utf-8 PYTHONUTF8=1 python3 -c "import sys; s=sys.stdin.read().strip(); print(s[:40])")"
  slug_re='^[a-z0-9]+(-[a-z0-9]+)*$'
  [[ "$slug" =~ $slug_re ]] \
    || as_die "$noun slug not allowed: \"${slug:-<empty>}\" (generated from title \"$title\") — $noun filenames accept lowercase english words, digits and single hyphens only; retry with a lowercase english title (words joined by hyphens)"
  printf '%s\n' "$slug"
}

# Insert a row after the separator line of a "## SECTION" table (becomes first
# data row).
# Usage: as_insert_row <file> <section> <row>
# NOTE: the row travels via ENVIRON, not -v — awk -v would unescape the `\|`
# cells produced by as_cell, silently corrupting escaped pipes. The heading is
# matched the way as_remove_row_section matches it (trailing blanks and a CR
# are shape, not content), and the inserted row keeps the file's line ending.
as_insert_row() {
  local file="$1" tmp rc=0
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  SEC="$2" ROW="$3" CR="$(printf '\r')" awk '
    BEGIN {
      sec = "## " ENVIRON["SEC"]
      esec = sec; gsub(/[][\\.^$*+?(){}|]/, "\\\\&", esec)
      cr = ENVIRON["CR"]
    }
    {
      line = $0
      if (cr != "" && substr(line, length(line)) == cr) line = substr(line, 1, length(line) - 1)
    }
    line ~ ("^" esec "[[:space:]]*$") { in_sec = 1; sec_seen = 1; crlf = ($0 != line); print; next }
    line ~ /^## / { in_sec = 0 }
    in_sec && line ~ /^\|[ :|-]+\|$/ && !inserted {
      print
      if (crlf) { printf "%s%s\n", ENVIRON["ROW"], cr } else { print ENVIRON["ROW"] }
      inserted = 1; next
    }
    { print }
    END { if (!inserted) exit (sec_seen ? 3 : 4) }
  ' "$file" > "$tmp" || rc=$?
  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp"
    case "$rc" in
      4) as_die "no \"## $2\" section in $file — the section was renamed or removed; restore it (templates/ register.md carries it) and re-run (nothing was written)" ;;
      *) as_die "the \"## $2\" table in $file has no header separator row — repair the table and re-run (nothing was written)" ;;
    esac
  fi
  as_atomic_write "$file" "$tmp"
}

# Insert a row into the first table of a file, after the last numeric-ID data
# row (chronological append); when the table has no numeric row yet, insert
# after its header separator. plan/index.md puts its main Plans table at the
# top and its Base plans table after a later section heading; every other
# helper targets a named section, so a new plan row appended at EOF would
# render with the Base columns. This targets the first (main) table only.
# Usage: as_insert_row_first_table <file> <row>
as_insert_row_first_table() {
  local file="$1" tmp rc=0
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  ROW="$2" CR="$(printf '\r')" awk '
    BEGIN { cr = ENVIRON["CR"] }
    {
      line[NR] = $0
      norm = $0
      if (cr != "" && substr(norm, length(norm)) == cr) norm = substr(norm, 1, length(norm) - 1)
      plain[NR] = norm
    }
    END {
      sep = 0
      for (i = 1; i <= NR; i++) if (plain[i] ~ /^\|[ :|-]+\|$/) { sep = i; break }
      if (!sep) exit 3
      end = NR
      for (i = sep + 1; i <= NR; i++) if (plain[i] ~ /^## /) { end = i - 1; break }
      pos = sep
      for (i = sep + 1; i <= end; i++) if (plain[i] ~ /^\| *[0-9][0-9][0-9][0-9] *\|/) pos = i
      for (i = 1; i <= NR; i++) {
        print line[i]
        if (i == pos) {
          if (cr != "" && line[i] != plain[i]) printf "%s%s\n", ENVIRON["ROW"], cr
          else print ENVIRON["ROW"]
        }
      }
    }
  ' "$file" > "$tmp" || rc=$?
  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp"
    as_die "$file has no table header separator — repair the main table and re-run (nothing was written)"
  fi
  as_atomic_write "$file" "$tmp"
}

# Delete table rows whose first column equals id (numeric or base:NNNN).
# Usage: as_remove_row <file> <id>
as_remove_row() {
  local file="$1" tmp id
  id="$(as_row_key "$2")"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -v id="$id" '
    BEGIN { pat="^ *\\| *" id " *\\|" }
    $0 ~ pat { next }
    { print }
  ' "$file" > "$tmp" && as_atomic_write "$file" "$tmp"
}

# Delete table rows whose first column equals id, bounded to one "## SECTION".
# Rows outside the section are never touched — the same id may legitimately
# appear in several sections (e.g. a plan id in Todo and in Done).
# The heading is matched LITERALLY (regex metachars escaped): a section name
# like `Recently done (last 10)` would otherwise be compiled as grouping parens and
# silently never match, leaving the row in place.
# Usage: as_remove_row_section <file> <section> <id>
as_remove_row_section() {
  local file="$1" tmp id
  id="$(as_row_key "$3")"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  SEC_ESC="$2" awk -v id="$id" '
    BEGIN {
      pat="^ *\\| *" id " *\\|"
      sec="## " ENVIRON["SEC_ESC"]
      esec=sec; gsub(/[][\\.^$*+?(){}|]/, "\\\\&", esec)
    }
    $0 ~ ("^" esec "[[:space:]]*$") { in_sec=1; print; next }
    /^## / { in_sec=0 }
    in_sec && $0 ~ pat { next }
    { print }
  ' "$file" > "$tmp" && as_atomic_write "$file" "$tmp"
}

# Delete the row whose SECOND column equals name, bounded to one "## SECTION".
# Used by the module removal paths: a register.md row must not outlive the
# module it describes (doctor [12] would report a module with neither half).
# The name is matched after trimming blanks and a CR, so LF and CRLF tables
# behave the same. Returns 0 when a row was removed, 1 when there was none
# (nothing is written then), and dies when the file cannot be read/replaced.
# Usage: as_remove_row_name <file> <section> <name>
as_remove_row_name() {
  local file="$1" tmp rc=0
  [ -f "$file" ] || as_die "as_remove_row_name: missing file: $file"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")" || as_die "as_remove_row_name: mktemp failed"
  SEC="$2" NAME="$3" CR="$(printf '\r')" awk '
    BEGIN {
      sec = "## " ENVIRON["SEC"]; esec = sec
      gsub(/[][\\.^$*+?(){}|]/, "\\\\&", esec)
      cr = ENVIRON["CR"]; want = ENVIRON["NAME"]
    }
    {
      line = $0
      if (cr != "" && substr(line, length(line)) == cr) line = substr(line, 1, length(line) - 1)
      if (line ~ ("^" esec "[[:space:]]*$")) { in_sec = 1; print; next }
      if (line ~ /^## /) in_sec = 0
      if (in_sec && line ~ /^ *\|/) {
        n = split(line, c, "|")
        cell = (n >= 2 ? c[2] : "")
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", cell)
        if (cell == want) { removed = 1; next }
      }
      print
    }
    END { exit (removed ? 0 : 1) }
  ' "$file" > "$tmp" || rc=$?
  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp"
    [ "$rc" -eq 1 ] && return 1
    as_die "as_remove_row_name: cannot rewrite $file"
  fi
  as_atomic_write "$file" "$tmp"
}

# Is NAME registered in the "## SECTION" table (second column equals name)?
# Scoped to the section like doctor [12]: the same token may legitimately be a
# cell in another table, and scanning the whole file would silently skip a
# registration. CR is trimmed, so an LF and a CRLF ledger answer the same.
# Returns 0 when registered, 1 when not; dies when the file cannot be read.
# Usage: as_module_registered <file> <name> [section]
as_module_registered() {
  local file="$1" name="$2" section="${3:-$SEC_REGISTERED}"
  [ -f "$file" ] || as_die "as_module_registered: missing file: $file"
  SEC="$section" NAME="$name" CR="$(printf '\r')" awk '
    BEGIN {
      sec = "## " ENVIRON["SEC"]; esec = sec
      gsub(/[][\\.^$*+?(){}|]/, "\\\\&", esec)
      cr = ENVIRON["CR"]; want = ENVIRON["NAME"]
    }
    {
      line = $0
      if (cr != "" && substr(line, length(line)) == cr) line = substr(line, 1, length(line) - 1)
      if (line ~ ("^" esec "[[:space:]]*$")) { in_sec = 1; next }
      if (line ~ /^## /) in_sec = 0
      if (in_sec && line ~ /^ *\|/) {
        n = split(line, c, "|")
        cell = (n >= 2 ? c[2] : "")
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", cell)
        if (cell == want) { found = 1; exit }
      }
    }
    END { exit (found ? 0 : 1) }
  ' "$file"
}

# Keep only the first <keep> data rows in a section table.
# Note: data rows matched by "| digit" prefix — designed for numeric-ID tables.
# Usage: as_truncate_section <file> <section> <keep>
as_truncate_section() {
  local file="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -v sec="## $2" -v keep="$3" '
    $0 == sec { in_sec=1; n=0; print; next }
    /^## / { in_sec=0 }
    in_sec && /^\| [0-9]/ { n++; if (n > keep) next }
    { print }
  ' "$file" > "$tmp" && as_atomic_write "$file" "$tmp"
}

# Paths a module directory holds, .gitkeep excluded. Every other entry counts —
# a symlink to a dataset and an empty run directory are content, not "nothing".
# Prints one path per line; no output means the directory holds nothing. A find
# failure leaves the output incomplete and returns non-zero: callers must treat
# that as "holds content", never as "empty".
# Usage: as_module_paths <dir>
as_module_paths() {
  [ -d "$1" ] || return 0
  find "$1" -mindepth 1 ! -name .gitkeep
}

# Number of content rows in the self-maintained tables of an entry file.
# A table starts at its first "|" row (leading blanks allowed) and ends at the
# first non-"|" line, so its first row is the header and its second the
# separator: a second table in the same section (or under a "###" subheading)
# never counts its header as data. CR is ignored. A row counts as content when
# it keeps at least two non-empty cells after comment stripping — a template row
# whose only text is the label beside a placeholder comment is not content yet.
# Any other non-blank line (prose, a bullet, an unclosed comment) is content:
# this predicate is the only guard before a removal, so it fails closed. A file
# that cannot be read makes awk exit non-zero — callers must treat that as
# "holds content", never as "empty".
as_content_rows() {
  [ -f "$1" ] || { printf '0\n'; return 0; }
  awk -v cr="$(printf '\r')" '
    function strip_comments(s,   c, t, e, out) {
      out = ""
      while (1) {
        c = index(s, "<!--")
        if (c == 0) { return out s }
        t = substr(s, c + 4)
        e = index(t, "-->")
        if (e == 0) { return s }
        out = out substr(s, 1, c - 1)
        s = substr(t, e + 3)
      }
    }
    function cells(s,   n, parts, i, c) {
      n = split(s, parts, "|")
      c = 0
      for (i = 1; i <= n; i++) {
        gsub(/^[ \t]+|[ \t]+$/, "", parts[i])
        if (parts[i] != "") c++
      }
      return c
    }
    {
      line = $0
      if (cr != "" && substr(line, length(line)) == cr) line = substr(line, 1, length(line) - 1)
      if (line ~ /^[ \t]*$/) { intable = 0; next }
      if (line ~ /^[ \t]*#/) { intable = 0; next }
      if (line ~ /^[ \t]*\|/) {
        if (intable == 0) { intable = 1; hdr = 1; next }
        if (hdr == 1) {
          hdr = 0
          if (line ~ /^[ \t]*\|[ :|-]+\|?[ \t]*$/) next
          if (cells(strip_comments(line)) >= 2) rows++
          next
        }
        if (cells(strip_comments(line)) >= 2) rows++
        next
      }
      intable = 0
      if (line ~ /^[ \t]*>/) next
      if (strip_comments(line) ~ /^[ \t]*$/) next
      prose = 1
    }
    END { if (prose) rows++; print rows + 0 }
  ' "$1"
}

# Read the Nth |-delimited field of the row whose first column equals id
# (numeric or base:NNNN).
# Escape-aware: \| cells are shielded before splitting and restored verbatim,
# so a title/desc containing an escaped pipe cannot shift the column positions.
# Usage: as_row_cell <file> <id> <colnum>
as_row_cell() {
  local esc id
  id="$(as_row_key "$2")"
  esc="$(printf '\037')"
  sed "s/\\\\|/$esc/g" "$1" | awk -F'|' -v id="$id" -v c="$3" -v esc="$esc" '
    BEGIN { pat="^\\| *" id " *\\|" }
    $0 ~ pat {
      gsub(/^ +| +$/, "", $c)
      gsub(esc, "\\|", $c)
      print $c
      exit
    }
  '
}

# Rewrite cells of the table row whose first column equals id, in place.
# Every further argument is <column>=<text>: the 1-based awk -F'|' position of
# the cell and its new content, written as " <text> " (an empty text leaves the
# cell blank). At most 6 cells per call; the row must exist.
# Escape-aware: \| cells are shielded before the -F'|' split and restored
# after, so an escaped pipe elsewhere in the row cannot shift the columns. The
# texts travel via ENVIRON, not -v — awk -v would unescape the \| cells
# produced by as_cell (same hazard as as_insert_row).
# Usage: as_set_row_cells <file> <id> <error message> <column>=<text>...
as_set_row_cells() {
  local file="$1" id="$2" err="$3" tmp esc prog="" n=0 col
  local v1="" v2="" v3="" v4="" v5="" v6=""
  shift 3
  esc="$(printf '\037')"
  while [ "$#" -gt 0 ]; do
    col="${1%%=*}"
    n=$((n + 1))
    [[ "$col" =~ ^[0-9]+$ ]] || as_die "as_set_row_cells: column must be numeric: $1"
    [ "$n" -le 6 ] || as_die "as_set_row_cells: at most 6 cells per call ($file)"
    case "$n" in
      1) v1="${1#*=}" ;;
      2) v2="${1#*=}" ;;
      3) v3="${1#*=}" ;;
      4) v4="${1#*=}" ;;
      5) v5="${1#*=}" ;;
      6) v6="${1#*=}" ;;
    esac
    prog="${prog}\$${col}=\" \" ENVIRON[\"V$n\"] \" \"; "
    shift
  done
  [ -n "$prog" ] || as_die "as_set_row_cells: no <column>=<text> argument ($file)"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  sed "s/\\\\|/$esc/g" "$file" \
    | V1="$v1" V2="$v2" V3="$v3" V4="$v4" V5="$v5" V6="$v6" \
      awk -F'|' -v id="$id" "
        BEGIN { pat=\"^\\\\| *\" id \" *\\\\|\"; found=0 }
        \$0 ~ pat { $prog out=\$1; for (i=2; i<=NF; i++) out=out \"|\" \$i; print out; found=1; next }
        { print }
        END { if (!found) exit 3 }
      " | sed "s/$esc/\\\\|/g" > "$tmp" || { rm -f "$tmp"; as_die "$err"; }
  as_atomic_write "$file" "$tmp"
}

# Fill-state gate: does the section under "## <heading>" carry real content?
# HTML comments (single- or multi-line) are guidance, not content — a filled
# section keeps its template comments, so emptiness is judged on what remains
# after stripping them. Exit 0 = non-empty non-comment line present.
# Usage: as_section_filled <file> <heading>
as_section_filled() {
  local file="$1"
  [ -f "$file" ] || return 1
  awk -v sec="## $2" '
    # text outside comment spans in s, when NOT currently inside a comment;
    # a span left open at end-of-line sets inc (the region continues next line)
    function strip_rest(s) {
      out = ""
      while (match(s, /<!--/)) {
        out = out substr(s, 1, RSTART - 1)
        s = substr(s, RSTART + 4)
        if (match(s, /-->/)) { s = substr(s, RSTART + 3) } else { inc = 1; return out }
      }
      return out s
    }
    {
      h = $0; sub(/[ \t\r]+$/, "", h)
      if (!in_sec && h == sec) { if (seen++) exit; in_sec=1; next }
      if (in_sec && /^## /) { in_sec=0 }
      if (in_sec) {
        line = ""
        if (!inc) line = strip_rest($0)
        else if (match($0, /-->/)) { inc = 0; line = strip_rest(substr($0, RSTART + 3)) }
        gsub(/^[ \t\r]+|[ \t\r]+$/, "", line)
        if (line != "") { print "filled"; exit }
      }
    }
  ' "$file" | grep -q filled
}

# Milestone boundary: print the exact ledger-commit command for the paths a
# transition script just touched. Scripts are the only writers of the ledger,
# so only they know the path set — printing it makes the per-transition commit
# one paste away instead of an agent-memory task (folded milestones were the
# failure mode). Call it LAST in a transition script: content work (readme
# updates, note distillation) lands in the same milestone commit. Paths are
# workspace-relative; the command pins $AS_ROOT absolute so it works from any
# cwd, including parallel swimlanes.
# Usage: as_commit_hint <commit-message> <relative-path>...
as_commit_hint() {
  local msg="$1"; shift
  echo "Next [MUST]: ledger-commit now (content work above rides the same commit) —"
  echo "  git -C \"$AS_ROOT\" add $* && git -C \"$AS_ROOT\" commit -m \"$msg\""
}

# Fill template placeholders {{ID}} {{TITLE}} {{DATE}} {{PLAN_ID}} {{NAME}} {{PURPOSE}}
# plus the handoff profile fields {{PROFILE}} {{BUDGET}} {{TOKENS}} {{SOURCE}} {{EVENTS}} {{SOURCE_TOKENS}}.
# Usage: PH_ID=.. PH_TITLE=.. as_fill_template <src> <dst>
# Intentionally direct (no tmp+mv): dst is always a NEW file — there is no
# existing content that a crash could truncate.
as_fill_template() {
  PH_ID="${PH_ID:-}" PH_TITLE="${PH_TITLE:-}" PH_DATE="${PH_DATE:-}" \
  PH_PLAN_ID="${PH_PLAN_ID:-}" PH_NAME="${PH_NAME:-}" PH_PURPOSE="${PH_PURPOSE:-}" \
  PH_PROFILE="${PH_PROFILE:-}" PH_BUDGET="${PH_BUDGET:-}" PH_TOKENS="${PH_TOKENS:-}" \
  PH_SOURCE="${PH_SOURCE:-}" PH_EVENTS="${PH_EVENTS:-}" PH_SOURCE_TOKENS="${PH_SOURCE_TOKENS:-}" \
  awk '
    function esc(s) { gsub(/\\/, "\\\\", s); gsub(/&/, "\\\\&", s); return s }
    {
      line=$0
      gsub(/{{ID}}/, esc(ENVIRON["PH_ID"]), line)
      gsub(/{{TITLE}}/, esc(ENVIRON["PH_TITLE"]), line)
      gsub(/{{DATE}}/, esc(ENVIRON["PH_DATE"]), line)
      gsub(/{{PLAN_ID}}/, esc(ENVIRON["PH_PLAN_ID"]), line)
      gsub(/{{NAME}}/, esc(ENVIRON["PH_NAME"]), line)
      gsub(/{{PURPOSE}}/, esc(ENVIRON["PH_PURPOSE"]), line)
      gsub(/{{PROFILE}}/, esc(ENVIRON["PH_PROFILE"]), line)
      gsub(/{{BUDGET}}/, esc(ENVIRON["PH_BUDGET"]), line)
      gsub(/{{TOKENS}}/, esc(ENVIRON["PH_TOKENS"]), line)
      gsub(/{{SOURCE}}/, esc(ENVIRON["PH_SOURCE"]), line)
      gsub(/{{EVENTS}}/, esc(ENVIRON["PH_EVENTS"]), line)
      gsub(/{{SOURCE_TOKENS}}/, esc(ENVIRON["PH_SOURCE_TOKENS"]), line)
      print line
    }
  ' "$1" > "$2"
}

# Replace a single line in-place (exact match old → new). Errors if not found.
# Usage: as_replace_line <file> <old> <new>
as_replace_line() {
  local file="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -v old="$2" -v new="$3" '
    $0 == old && !done { print new; done=1; next }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; as_die "Line not found: $2 ($file)"; }
  as_atomic_write "$file" "$tmp"
}

# Insert a line after the first occurrence of a heading.
# Usage: as_insert_after <file> <heading> <line>
as_insert_after() {
  local file="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -v heading="$2" -v line="$3" '
    $0 == heading && !done { print; print line; done=1; next }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; as_die "Line not found: $2 ($file)"; }
  as_atomic_write "$file" "$tmp"
}

# Insert a line after the first line that STARTS WITH prefix (dynamic content safe).
# Usage: as_insert_after_prefix <file> <prefix> <line>
as_insert_after_prefix() {
  local file="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -v pre="$2" -v line="$3" '
    index($0, pre) == 1 && !done { print; print line; done=1; next }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; as_die "Prefix line not found: $2 ($file)"; }
  as_atomic_write "$file" "$tmp"
}

# Append a line at the end of a section (before next ## or EOF).
# Usage: as_append_to_section <file> <section> <line>
# NOTE: the line travels via ENVIRON, not -v — awk -v would unescape the `\|`
# cells produced by as_cell, silently corrupting escaped pipes (same as
# as_insert_row).
# A blank separator line is kept between the section's last content line and
# the next heading (appends used to butt the entry against the following
# "## ..." with no blank line). Stale trailing blanks are dropped before the
# insert so repeated appends stay single-spaced.
as_append_to_section() {
  local file="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  LINE="$3" awk -v sec="## $2" '
    function flush_buf() {
      while (b > 0 && buf[b] ~ /^[ \t]*$/) b--
      for (i=1; i<=b; i++) print buf[i]
      if (!inserted) { print ENVIRON["LINE"]; inserted=1; last=ENVIRON["LINE"] }
      b=0
    }
    $0 == sec { in_sec=1; print; next }
    in_sec && /^## / {
      flush_buf()
      if (last !~ /^[ \t]*$/) { print ""; last="" }
      in_sec=0; print; next
    }
    in_sec { buf[++b] = $0; next }
    { print }
    END {
      if (in_sec) flush_buf()
      if (!inserted) exit 3
    }
  ' "$file" > "$tmp" || { rm -f "$tmp"; as_die "Section not found: ## $2 ($file)"; }
  as_atomic_write "$file" "$tmp"
}

# ---- Concurrency lock + temp cleanup ----
# mkdir-based spinlock called by the write scripts.
# Also creates $AS_TMPDIR and installs an EXIT trap to clean both.
# Stale-lock recovery: a SIGKILLed writer leaves the lock behind and every
# subsequent writer would spin forever. A lock whose owner PID is dead is
# stale; a pid-less lock (crash mid-acquire) older than the grace window is
# treated as stale too. A pid file that is empty / unreadable / non-numeric
# (crash between mkdir and pid write, or a partial write) also falls back to
# the mtime grace path — never spin forever on it (fail-open). Liveness is
# checked with `ps -p PID -o pid=` (empty output = no such process), which
# answers across users where `kill -0` would fail with EPERM. Two bounds
# cap the residual risks: a live pid on a lock older than
# AS_LOCK_STALE_HOURS is a recycled pid, not a writer (the mtime is the
# acquisition time and never refreshes during a hold) — stale; and the
# acquire wait itself is capped at AS_LOCK_TIMEOUT_SECONDS, after which the
# waiter exits non-zero naming the holder pid and lock path instead of
# spinning forever. Only the wait is capped — a stale takeover runs
# whenever staleness says so.
as_lock() {
  local owner stale pidtmp wait_start
  # A parent transaction may already hold the workspace lock and delegate to a
  # child workspace script. Re-acquiring would deadlock; the child only needs
  # its private temp dir and a cleanup trap, never a second lock.
  if [ "${AS_LOCK_EXTERNAL:-0}" = "1" ]; then
    AS_TMPDIR="$(mktemp -d "$AS_ROOT/.scripts-tmp.XXXXXXXX")"
    trap 'rm -rf "$AS_TMPDIR" 2>/dev/null || true' EXIT
    return 0
  fi
  wait_start="${SECONDS:-0}"
  while ! mkdir "$AS_ROOT/.scripts.lock" 2>/dev/null; do
    owner="$(cat "$AS_ROOT/.scripts.lock/pid" 2>/dev/null || true)"
    stale=""
    if [ -n "$owner" ] && [[ "$owner" =~ ^[0-9]+$ ]]; then
      # parseable owner PID: stale iff the process no longer exists — or,
      # pid-reuse guard, the process lives but the lock predates the
      # stale-hours threshold (a lock is never refreshed during a hold)
      if [ -n "$(ps -p "$owner" -o pid= 2>/dev/null)" ]; then
        [ -n "$(find "$AS_ROOT/.scripts.lock" -mmin +$((AS_LOCK_STALE_HOURS * 60)) 2>/dev/null | head -1)" ] && stale=1
      else
        stale=1
      fi
    elif [ -n "$(find "$AS_ROOT/.scripts.lock" -mmin +5 2>/dev/null | head -1)" ]; then
      # pid file missing / empty / unreadable / non-numeric → mtime grace path
      stale=1
    fi
    if [ -n "$stale" ]; then
      # Atomic claim: mv IS the claim — exactly one waiter wins it; losers
      # find the source gone, re-loop, and see the new holder's live lock.
      # Never `rm -rf` the lock in place: a concurrent claimant could then
      # delete a freshly re-acquired live lock. Unconditional — the acquire
      # timeout below bounds only waiting on a live holder.
      if mv "$AS_ROOT/.scripts.lock" "$AS_ROOT/.scripts.lock.stale.$$" 2>/dev/null; then
        rm -rf "$AS_ROOT/.scripts.lock.stale.$$"
      fi
      continue
    fi
    # Live-holder wait is bounded: a holder alive this long is a stuck
    # writer, not a critical section — name it and give up rather than
    # spin forever.
    if (( ${SECONDS:-0} - wait_start >= AS_LOCK_TIMEOUT_SECONDS )); then
      as_die "as_lock: timed out after ${AS_LOCK_TIMEOUT_SECONDS}s waiting for $AS_ROOT/.scripts.lock (held by pid ${owner:-unknown})"
    fi
    sleep 0.2
  done
  # Placeholder pid FIRST, written directly (a single tiny write —
  # effectively atomic in practice, though not guaranteed): between mkdir
  # success and the trap installation a TERM/KILL would otherwise leave a
  # pid-less lock. With the pid on disk the next writer liveness-checks
  # this shell and takes the lock over as stale.
  printf '%s' "$$" > "$AS_ROOT/.scripts.lock/pid"
  # Refine the owner PID atomically (tmp + mv) over the placeholder: a
  # crash mid-write can never leave an empty or half-written pid file.
  pidtmp="$(mktemp "$AS_ROOT/.scripts.lock/pid.XXXXXXXX")"
  printf '%s' "$$" > "$pidtmp"
  mv -f "$pidtmp" "$AS_ROOT/.scripts.lock/pid"
  AS_TMPDIR="$(mktemp -d "$AS_ROOT/.scripts-tmp.XXXXXXXX")"
  trap '
    rm -rf "$AS_TMPDIR" 2>/dev/null || true
    # Ownership guard: only the recorded owner PID may tear the lock down,
    # so a process whose lock was legitimately taken over (stale-claim race)
    # can never delete the new holder live lock on EXIT.
    if [ "$(cat "$AS_ROOT/.scripts.lock/pid" 2>/dev/null || true)" = "$$" ]; then
      rm -rf "$AS_ROOT/.scripts.lock" 2>/dev/null || true
    fi
  ' EXIT
}
