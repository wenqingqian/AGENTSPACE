#!/usr/bin/env bash
set -euo pipefail

# update-preflight.sh — read-only pre-flight report for a workspace update.
# Usage: update-preflight.sh <PROJECT_ROOT> <TARGET_VERSION> [--scan <token>...]
#
# Every check prints key: value lines; a 'blocked:' line means STOP — the update
# must not start. The last line is PREFLIGHT: GO (exit 0) or PREFLIGHT: STOP
# (exit 1). The script writes nothing under the workspace: it is safe to run at
# any time, including before the user commits.
#
# PROJECT_ROOT is the directory containing AGENTSPACE/ — explicit, never walked
# up from the current directory.

usage() {
  printf 'Usage: update-preflight.sh <PROJECT_ROOT> <TARGET_VERSION> [--scan <token>...]\n' >&2
  exit 3
}

[ "$#" -ge 2 ] || usage
UL_PROJECT_ROOT="$1"
TARGET="$2"
shift 2
SCAN=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --scan)
      shift
      _n=0
      while [ "$#" -gt 0 ]; do
        case "$1" in --*) break ;; esac
        SCAN+=("$1"); shift; _n=$((_n + 1))
      done
      [ "$_n" -gt 0 ] || usage
      ;;
    *) usage ;;
  esac
done

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/update-lib.sh"

BLOCKED=""
block() { BLOCKED="${BLOCKED}blocked: $1"$'\n'; }

finish() {
  if [ -n "$BLOCKED" ]; then
    printf '%s' "$BLOCKED"
    printf 'PREFLIGHT: STOP\n'
    exit 1
  fi
  printf 'PREFLIGHT: GO\n'
  exit 0
}

# ---- 1. workspace shape ----
ul_kv workspace "$WS"
ul_kv target_version "$TARGET"
if [ ! -d "$WS" ] || [ ! -d "$WS/scripts" ]; then
  block "not an AGENTSPACE workspace (expected $WS/scripts/)"
  finish
fi
# The edition decides what an update of this workspace has to do beyond the
# changelog chain: a light one is expanded to the full workspace.
_edition="full"
if [ -f "$WS/AGENTS.md" ] && [ "$(ul_agents_edition "$WS/AGENTS.md")" = light ]; then _edition=light; fi
ul_kv edition "$_edition"

# ---- 2. ledger repository: the ledger must own its history ----
# Without its own .git every git command silently operates on the host
# repository, so a rollback tag or a reset can never target the ledger. A .git
# file or symlink is accepted only when it is a genuine linked worktree of
# this ledger (ul_ledger_own_repo); anything else is a foreign gitdir and the
# whole transaction would run on foreign history.
if [ ! -e "$WS/.git" ]; then
  _top="$(ul_git_top "$WS")"
  if [ -n "$_top" ]; then
    block "ledger has no git repository of its own; git falls through to $_top"
  else
    block "ledger has no git repository of its own"
  fi
elif ! ul_ledger_own_repo; then
  block "ledger .git does not belong to the ledger (a gitdir file or symlink pointing at another repository) — restore the ledger's own repository first"
fi

# ---- 3. clean tree, no operation in progress ----
if ul_ledger_own_repo; then
  _gd="$(git -C "$WS" rev-parse --git-dir 2>/dev/null || true)"
  case "$_gd" in
    /*) _gdir="$_gd" ;;
    *) _gdir="$WS/$_gd" ;;
  esac
  for _op in MERGE_HEAD rebase-merge rebase-apply CHERRY_PICK_HEAD; do
    if [ -e "$_gdir/$_op" ]; then
      block "a git operation is in progress in the ledger repo ($_op) — finish or abort it first"
    fi
  done
  # --untracked-files=all overrides a status.showUntrackedFiles=no config:
  # an untracked file hidden from the report would still be destroyed by the
  # rollback's git clean.
  _dirty="$(git -C "$WS" status --porcelain --untracked-files=all 2>/dev/null || true)"
  if [ -n "$_dirty" ]; then
    _n="$(printf '%s\n' "$_dirty" | wc -l | tr -d ' ')"
    block "ledger has uncommitted changes ($_n path(s)) — commit or stash them first, then re-run"
    printf '%s\n' "$_dirty" | while IFS= read -r _l; do
      [ -n "$_l" ] || continue
      printf 'dirty_path: %s\n' "$(printf '%s' "$_l" | cut -c4-)"
    done
  fi
fi

# ---- 4. current version ----
HAVE_CUR=0
CUR=""
if [ ! -f "$WS/.agentspace-version.json" ]; then
  CUR="0.1.0"
  HAVE_CUR=1
  ul_kv note "no .agentspace-version.json — treating the workspace as v0.1.0 (legacy workspace)"
elif ! ul_ver_valid "$(ul_marker_version)"; then
  block "workspace version marker is not a strict N.N.N version: '$(ul_marker_version)'"
else
  CUR="$(ul_marker_version)"
  HAVE_CUR=1
fi
if [ "$HAVE_CUR" -eq 1 ]; then
  ul_kv current_version "$CUR"
else
  ul_kv current_version "unknown"
fi

# ---- 5. target version ----
HAVE_TARGET=0
if ! ul_ver_valid "$TARGET"; then
  block "target version is not a strict N.N.N version: '$TARGET'"
elif [ ! -f "$VERSIONS/v$TARGET/architecture.json" ]; then
  block "no architecture archive for target v$TARGET (expected versions/v$TARGET/architecture.json)"
else
  HAVE_TARGET=1
fi

# ---- 6. direction ----
DIR=""
if [ "$HAVE_CUR" -eq 1 ] && [ "$HAVE_TARGET" -eq 1 ]; then
  case "$(ul_ver_cmp "$CUR" "$TARGET")" in
    -1) DIR=upgrade ;;
    0) DIR=current ;;
    1) DIR=downgrade ;;
  esac
  ul_kv direction "$DIR"
  if [ "$DIR" = "downgrade" ]; then
    block "workspace v$CUR is newer than plugin v$TARGET; downgrade is unsupported — use a plugin at least as new as the workspace"
  fi
  if [ "$DIR" = "upgrade" ]; then
    _cur_major="${CUR%%.*}"
    _target_major="${TARGET%%.*}"
    if [ "$_target_major" -ge 2 ] && [ "$_cur_major" -lt "$_target_major" ]; then
      block "cross-major upgrade v$CUR → v$TARGET is unsupported; version 2.0 starts with a new workspace and writes nothing to a 1.x ledger"
    fi
  fi
fi

# ---- informational warnings (never block) ----
warn_environment() {
  if ul_ledger_own_repo; then
    _gd="$(git -C "$WS" rev-parse --git-dir 2>/dev/null || true)"
    case "$_gd" in
      /*) _gdir="$_gd" ;;
      *) _gdir="$WS/$_gd" ;;
    esac
    _hooks=""
    if [ -d "$_gdir/hooks" ]; then
      for _h in "$_gdir/hooks"/*; do
        [ -f "$_h" ] || continue
        case "$_h" in *.sample) continue ;; esac
        if [ -x "$_h" ]; then _hooks="$_hooks $(basename "$_h")"; fi
      done
    fi
    if [ -n "$_hooks" ]; then
      ul_kv warn "ledger repo has executable git hooks:$_hooks — a hook can rewrite or block the update commit"
    fi
    _hp="$(git -C "$WS" config --get core.hooksPath 2>/dev/null || true)"
    if [ -n "$_hp" ]; then
      ul_kv warn "ledger repo sets core.hooksPath=$_hp — hooks there run on the update commit"
    fi
  fi
  _host="$(ul_git_top "$UL_PROJECT_ROOT")"
  if [ -n "$_host" ] && [ "$_host" != "$WS" ]; then
    _rel="${WS#"$_host"/}"
    if ! git -C "$_host" check-ignore -q -- "$_rel" 2>/dev/null; then
      ul_kv warn "host repository $_host does not ignore $_rel — a host commit can swallow the ledger"
    fi
  fi
  # the parallel lane lock directory lives at the PROJECT root, not in the ledger
  if [ -d "$UL_PROJECT_ROOT/.locks" ]; then
    ul_kv warn "parallel lane locks present ($UL_PROJECT_ROOT/.locks/) — do not update while lanes are in flight"
  fi
  if [ -f "$WS/.agentspace-parallel-workspace.txt" ] && grep -q '^PLAN|' "$WS/.agentspace-parallel-workspace.txt" 2>/dev/null; then
    ul_kv warn "active parallel lanes in .agentspace-parallel-workspace.txt — do not update while lanes are in flight"
  fi
  return 0
}

# Scratch space for the read-only comparisons; removed on exit. Preflight never
# writes inside the workspace, so it lives under /tmp.
PF_SCRATCH=""
ul_cleanup() { [ -n "$PF_SCRATCH" ] && rm -rf "$PF_SCRATCH"; return 0; }
trap ul_cleanup EXIT

# Workspace text inside the plugin-managed area of AGENTS.md that the canonical
# asset does not have (workspace-owned sections are left out). Information for
# the plan: a deliberately customized workspace produces lines here.
print_agents_drift() {
  [ -f "$WS/AGENTS.md" ] || return 0
  [ -f "$ASSETS/AGENTS.md" ] || return 0
  PF_SCRATCH="$(mktemp -d /tmp/as-update-preflight.XXXXXX)" || return 0
  local line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    ul_kv managed_drift "$line"
  done <<< "$(ul_agents_drift "$WS/AGENTS.md" "$PF_SCRATCH")"
  return 0
}

# ---- 7. same version: integrity instead of a plan ----
run_integrity() {
  local rel a b mismatches="" nmis=0 problems=""
  for rel in $(ul_managed_files); do
    if [ "$rel" = ".gitignore" ]; then
      a="$(ul_gitignore_managed_region "$ASSETS/.gitignore")"
      b="$(ul_gitignore_managed_region "$WS/.gitignore")"
      if [ "$a" != "$b" ]; then mismatches="$mismatches $rel"; fi
    else
      if ! cmp -s "$ASSETS/$rel" "$WS/$rel" 2>/dev/null; then mismatches="$mismatches $rel"; fi
    fi
  done
  nmis=0
  for rel in $mismatches; do nmis=$((nmis + 1)); done
  _mv="$(ul_marker_version)"
  _av="$(ul_arch_version)"
  ul_kv marker_version "${_mv:-<none>}"
  ul_kv architecture_version "${_av:-<none>}"
  if [ "$nmis" -gt 0 ]; then
    for rel in $mismatches; do printf 'mismatch: %s\n' "$rel"; done
    problems="$nmis managed file(s) differ from the assets"
  fi
  if [ "$_mv" != "$_av" ]; then
    problems="${problems:+$problems; }marker version (${_mv:-<none>}) and architecture version (${_av:-<none>}) disagree"
  fi
  _drc=0
  if [ -f "$WS/scripts/doctor.sh" ]; then
    bash "$WS/scripts/doctor.sh" >/dev/null 2>&1 || _drc=$?
  else
    _drc=127
  fi
  ul_kv doctor_exit "$_drc"
  if [ "$_drc" -ne 0 ]; then
    problems="${problems:+$problems; }doctor reports issues"
  fi
  warn_environment
  print_agents_drift
  if [ -z "$problems" ]; then
    if [ "$_edition" = light ]; then
      ul_kv note "light workspace at v$TARGET — the version is current, but the workspace can still be expanded to the full one (update skill, step 1)"
    fi
    printf 'PREFLIGHT: ALREADY-CURRENT (consistent)\n'
    exit 0
  fi
  block "workspace is at v$TARGET but $problems — do not update; repair or reinstall the workspace first"
  finish
}

# ---- 8. symlinks in the managed set ----
check_symlinks() {
  local off offenders
  offenders="$(ul_symlink_offenders)"
  [ -n "$offenders" ] || return 0
  while IFS= read -r off; do
    [ -n "$off" ] || continue
    block "managed path is a symlink (writing through it would leave the workspace): $off"
  done <<< "$offenders"
  return 0
}

# ---- 9. archive chain ----
check_chain() {
  local all a prev chain="" declared cl
  all="$(ul_archives)"
  prev=""
  for a in $all; do
    if [ "$(ul_ver_cmp "$a" "$CUR")" = "1" ] && [ "$(ul_ver_cmp "$a" "$TARGET")" != "1" ]; then
      cl="$VERSIONS/v$a/CHANGELOG.md"
      if [ ! -f "$cl" ]; then
        block "archive chain gap: v$a has no CHANGELOG.md"
      fi
      if [ ! -f "$VERSIONS/v$a/architecture.json" ]; then
        block "archive chain gap: v$a has no architecture.json"
      fi
      if [ -n "$prev" ] && [ -f "$cl" ]; then
        if ! grep -Fq "Upgrade from v$prev" "$cl" 2>/dev/null; then
          block "archive chain gap: v$a CHANGELOG does not declare 'Upgrade from v$prev'"
        fi
      fi
      if [ -z "$chain" ] && [ -f "$cl" ]; then
        declared="$(sed -n 's/.*Upgrade from v\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' "$cl" 2>/dev/null | head -1 || true)"
        if [ -z "$declared" ]; then
          block "archive chain gap: v$a CHANGELOG has no 'Upgrade from vX.Y.Z' line"
        elif [ "$(ul_ver_cmp "$declared" "$CUR")" = "1" ]; then
          block "archive chain gap: v$a upgrades from v$declared, newer than the workspace v$CUR"
        fi
      fi
      chain="$chain v$a"
    fi
    prev="$a"
  done
  chain="${chain# }"
  if [ -z "$chain" ]; then
    block "archive chain gap: no archive above v$CUR up to v$TARGET"
  fi
  ul_kv chain "$chain"
}

# ---- plan keys ----
plan_keys() {
  local rel new_content cur_content
  for rel in $(ul_managed_files); do
    if [ "$rel" = ".gitignore" ]; then
      new_content="$(ul_gitignore_merged "$WS/.gitignore")"
      cur_content="$(cat "$WS/.gitignore" 2>/dev/null || true)"
      if [ "$new_content" != "$cur_content" ]; then ul_kv will_change "$rel"; fi
    else
      if ! cmp -s "$ASSETS/$rel" "$WS/$rel" 2>/dev/null; then ul_kv will_change "$rel"; fi
    fi
  done
  ul_kv gitignore_user_lines "$(ul_gitignore_user_line_count "$WS/.gitignore")"
}

# ---- reference scan ----
scan_tokens() {
  local f c imm total=0
  [ "${#SCAN[@]}" -gt 0 ] || return 0
  while IFS=$'\t' read -r f c imm; do
    [ -n "$f" ] || continue
    if [ "$imm" = "immutable" ]; then
      ul_kv refscan_immutable "$f ($c)"
    else
      ul_kv refscan "$f ($c)"
    fi
    total=$((total + c))
  done <<< "$(ul_refscan "${SCAN[@]}")"
  ul_kv refscan_total "$total"
  return 0
}

case "$DIR" in
  downgrade)
    # Nothing to plan: the remaining checks exist to prepare mutations, and no
    # mutation is allowed. Keys above are the report.
    warn_environment
    finish
    ;;
  current)
    run_integrity
    ;;
  upgrade)
    check_symlinks
    check_chain
    plan_keys
    scan_tokens
    warn_environment
    finish
    ;;
  *)
    # Marker or target unusable: report what is known and stop.
    warn_environment
    finish
    ;;
esac
