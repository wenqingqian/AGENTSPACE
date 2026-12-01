#!/usr/bin/env bash
# Pre-commit gate for registered key code repos (commit discipline).
#   commit-check.sh <repo-path> "<draft-message>"
# Exit 0 = pass (warnings allowed through, they must be shown to the user);
# exit 1 = blocked (violations listed, one full batch — never drip-feed);
# exit 2 = repo not registered in .agentspace-repos (propose registration to
# the user first; on confirmation: repos.sh --add <path>). A linked worktree
# of a registered repo gates as that repo (lane checkouts need no own row);
# exit 3 = usage/precondition error (missing draft-message / not inside a git
# worktree) — fails closed, never a silent PASS.
# Checks: staged file paths · staged diff ADDED lines (code/comments/string
# literals — bookkeeping-id ban, same lib.sh single source as the message ban;
# deletions, binary files and pure renames never match) · draft message.
# Plus a report-only wide-net CANDIDATE layer (plan/iteration word adjacent to
# digits, any separator — lib.sh COMMIT_CANDIDATE_*_RE): candidates are listed
# for explicit agent adjudication and NEVER alter the exit code — hard hits
# stay hard hits (exit 1), and the candidate list rides along either way for
# full attribution.
#   commit-check.sh <repo-path> --commit "<message>"
#       Gate, then commit the gated message in one step with
#       --cleanup=verbatim — the message the gate approved is what git
#       records (copy-paste drift between gate and commit is otherwise
#       undetected). Report-only candidate lines are NOT blockers: --commit
#       proceeds over listed candidates, adjudication belongs to the caller.
# READ-ONLY by default: plain mode never touches the repo, its index, or the
# workspace; --commit obviously performs the commit it names. No --force valve
# by design — a blocked commit is rewritten, not forced through.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

# The draft message is REQUIRED: the message ban must never be silently
# skipped (an omitted message must not produce a PASS identical to a checked
# one) — fail closed with the usage-error code 3.
[ $# -ge 2 ] || { printf 'error: usage: commit-check.sh <repo-path> "<draft-message>" | commit-check.sh <repo-path> --commit "<message>"\n' >&2; exit 3; }
REPO_ARG="$1"; MODE="check"; MSG="$2"
if [ "$MSG" = "--commit" ]; then
  [ $# -eq 3 ] || { printf 'error: usage: commit-check.sh <repo-path> --commit "<message>"\n' >&2; exit 3; }
  MODE="commit"; MSG="$3"
fi

REPO="$(as_repo_canon "$REPO_ARG")" || { printf 'error: not inside a git worktree: %s\n' "$REPO_ARG" >&2; exit 3; }
# The AGENTSPACE ledger repo is always exempt (repos.sh refuses it at the
# door) — misapplying the gate to the workspace gets an actionable message,
# not a dead-end "register it first" hint.
if [ "$REPO" = "$AS_ROOT" ]; then
  printf 'error: the AGENTSPACE ledger repo is always exempt — commit discipline applies to registered key code repos only\n' >&2
  exit 2
fi
if ! as_repo_registered "$REPO_ARG"; then
  # v1.5.2: a linked worktree of a registered repo IS the registered repo for
  # gating purposes — resolve its main checkout and check the registry row
  # against that. An agentspace-parallel lane checkout (branch plan-NNNN) then
  # passes the gate without its own registration row; staged content is still
  # read from the worktree being gated ($REPO), only the registry lookup maps
  # through the main checkout.
  MAIN_WT="$(as_repo_main_worktree "$REPO" 2>/dev/null || true)"
  if [ -z "$MAIN_WT" ] || [ "$MAIN_WT" = "$REPO" ] || ! as_repo_registered "$MAIN_WT"; then
    printf 'error: not a registered key code repo: %s\n' "$REPO" >&2
    printf '       registration requires user confirmation; then: repos.sh --add <path>\n' >&2
    exit 2
  fi
  printf 'note: %s is a linked worktree of registered repo %s — gated as the same repo\n' "$REPO" "$MAIN_WT"
fi

blocks=0; warns=0; block_lines=""; warn_lines=""

# ---- staged files (added/copied/modified/renamed/type-changed; -M + R in the
# filter so a rename is one record — a file renamed INTO a blocked path (e.g.
# top-level wandb/) is path-checked under its new name, and rename+edit hunks
# reach the content scan below) ----
staged=0
while IFS= read -r -d '' p; do
  [ -n "$p" ] || continue
  staged=$((staged + 1))
  top="${p%%/*}"; base="$(basename "$p")"; reasons=""
  # workspace content never belongs in a code repo (nested form)
  case "$top" in
    AGENTSPACE) reasons="${reasons}workspace path leaked into a code repo; " ;;
  esac
  # experiment-output signatures: tfevents basename / wandb / mlruns / lightning_logs
  case "$base" in
    events.out.tfevents.*) reasons="${reasons}experiment-output signature (tensorboard event file); " ;;
  esac
  for d in $COMMIT_SIG_DIRS; do
    [ "$top" = "$d" ] && { reasons="${reasons}experiment-output signature (top-level dir $d/); "; break; }
  done
  if [ -n "$reasons" ]; then
    blocks=$((blocks + 1)); block_lines="${block_lines}  - $p — ${reasons%; }"$'\n'
    continue
  fi
  # blob size (staged content, not worktree): hard block at/above 50MB
  sz="$(git -C "$REPO" cat-file -s ":$p" 2>/dev/null || printf '0')"
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$sz" -ge "$COMMIT_BLOCK_BYTES" ]; then
    blocks=$((blocks + 1))
    block_lines="${block_lines}  - $p ($((sz / 1048576))MB) — single file ≥ $((COMMIT_BLOCK_BYTES / 1048576))MB"$'\n'
    continue
  fi
  # warn level: data/model extensions ≥100KB, top-level output dirs
  w=""
  ext="$(printf '%s' "${base##*.}" | tr 'A-Z' 'a-z')"
  if [ "$ext" != "$base" ] && [ "$sz" -ge "$COMMIT_WARN_BYTES" ]; then
    for e in $COMMIT_DATA_EXTS; do
      [ "$ext" = "$e" ] && { w="data/model extension ≥$((COMMIT_WARN_BYTES / 1024))KB — check it is not a leaked experiment artifact (test fixtures are legitimate)"; break; }
    done
  fi
  for d in $COMMIT_OUT_DIRS; do
    [ "$top" = "$d" ] && { w="${w:+$w; }top-level output dir $d/ — check it is not hardcoded program output"; break; }
  done
  if [ -n "$w" ]; then
    warns=$((warns + 1)); warn_lines="${warn_lines}  - $p — $w"$'\n'
  fi
done < <(git -C "$REPO" diff -M --name-only -z --diff-filter=ACMRT --cached 2>/dev/null || true)
# Deletions count as staging too (a pure `git rm` commit is a real commit);
# they are appended after the ACMRT pass so the per-file content scans above
# keep their code-path (a deleted path has no staged blob to inspect).
while IFS= read -r -d '' p; do
  [ -n "$p" ] || continue
  staged=$((staged + 1))
done < <(git -C "$REPO" diff --name-only -z --diff-filter=D --cached 2>/dev/null || true)

# ---- draft message: canonical bookkeeping-id ban (whole message, case-insensitive) ----
msg_cands=""
if [ -n "$MSG" ]; then
  hit="$(printf '%s' "$MSG" | grep -inE "$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE" 2>/dev/null || true)"
  if [ -n "$hit" ]; then
    blocks=$((blocks + 1))
    block_lines="${block_lines}  - message: carries a workspace bookkeeping reference (plan:NNNN / base:NNNN / iteration_NNNN / exp_NNNN) — attribution lives in the iteration readme host SHA; a commit message must not carry:"$'\n'
    while IFS= read -r h; do
      block_lines="${block_lines}      line ${h%%:*}: ${h#*:}"$'\n'
    done <<< "$hit"
  fi
  # ---- draft message: wide-net candidates (report-only — never block) ----
  # Same surface as the ban scan, wider net (COMMIT_CANDIDATE_*_RE). Positional
  # dedup: a line already hard-hit by the canonical pair is owned by the ban
  # scan and filtered out here, so it is never listed twice.
  msg_cands="$(printf '%s' "$MSG" | grep -inE "$COMMIT_CANDIDATE_PLAN_RE|$COMMIT_CANDIDATE_ITER_RE" 2>/dev/null || true)"
  if [ -n "$msg_cands" ] && [ -n "$hit" ]; then
    _banned=" $(printf '%s\n' "$hit" | cut -d: -f1 | tr '\n' ' ')"
    _kept=""
    while IFS= read -r _c; do
      [ -n "$_c" ] || continue
      case "$_banned" in *" ${_c%%:*} "*) continue ;; esac
      _kept="${_kept}${_c}"$'\n'
    done <<< "$msg_cands"
    msg_cands="$(printf '%s' "$_kept")"
  fi
fi
# ---- draft message: blank title (deterministic quality rule, single source lib.sh) ----
if as_msg_title_blank "$MSG"; then
  blocks=$((blocks + 1))
  block_lines="${block_lines}  - message: empty or blank title — the title (first line) must be a one-line description of the code change"$'\n'
fi

# ---- staged diff content: bookkeeping-id ban on ADDED lines (code + comments) ----
# Same single-source regexes as the message ban (lib.sh, via as_diff_added_hits):
# what may not be said in the message may not be smuggled in through a comment
# or a string literal. Only ADDED lines are tested — deleting an old leak never
# blocks. Binary files emit no hunks; pure renames carry no added lines. The
# diff runs with --no-ext-diff and pinned prefixes so a repo-local diff driver
# or prefix config cannot blind or mangle the scan; a failed diff read fails
# CLOSED (exit 3) — an unreadable staged diff must never look like "no hits";
# matcher knobs are pinned at the call (ambient AS_* env cannot weaken the
# gate scan).
_d="$(mktemp)"
if ! git -C "$REPO" -c diff.noprefix=false -c diff.mnemonicprefix=false diff --cached --no-ext-diff -M -U0 --diff-filter=ACMRT >"$_d" 2>/dev/null; then
  rm -f "$_d"; printf 'error: staged diff unreadable — fails closed\n' >&2; exit 3
fi
content_hits="$(AS_BAN_RE="$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE" AS_LINE_MAX=0 as_diff_added_hits <"$_d" 2>/dev/null || true)"
# Wide-net candidates on the SAME staged diff, knobs pinned at the call like
# the ban scan. The candidate layer can never fail the gate (no exit-code
# voice), so its read fails open to an empty list; dedup vs the canonical pair
# is enforced inside as_diff_added_candidates — a canonical-hit line is never
# re-listed here.
content_cands="$(AS_BAN_RE="$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE" AS_CAND_RE="$COMMIT_CANDIDATE_PLAN_RE|$COMMIT_CANDIDATE_ITER_RE" AS_LINE_MAX=0 as_diff_added_candidates <"$_d" 2>/dev/null || true)"
rm -f "$_d"
if [ -n "$content_hits" ]; then
  blocks=$((blocks + 1))
  block_lines="${block_lines}  - content: an added line (code/comment) carries a workspace bookkeeping reference (plan:NNNN / base:NNNN / iteration_NNNN / exp_NNNN) — code and comments describe the change itself, attribution lives in the iteration readme host SHA:"$'\n'
  while IFS=$'\t' read -r hp hl hx; do
    [ -n "$hp" ] || continue
    if [ "$hl" = "-more" ]; then
      block_lines="${block_lines}      $hp — $hx"$'\n'
    else
      block_lines="${block_lines}      $hp:$hl — $hx"$'\n'
    fi
  done <<< "$content_hits"
fi

# ---- candidate assembly (report-only — candidates have no exit-code voice) ----
cands=0; cand_lines=""
if [ -n "$msg_cands" ]; then
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    cands=$((cands + 1))
    cand_lines="${cand_lines}  - message line ${c%%:*}: ${c#*:}"$'\n'
  done <<< "$msg_cands"
fi
if [ -n "$content_cands" ]; then
  while IFS=$'\t' read -r chp chl chx; do
    [ -n "$chp" ] || continue
    if [ "$chl" = "-more" ]; then
      cand_lines="${cand_lines}      $chp — $chx"$'\n'
    else
      cands=$((cands + 1))
      cand_lines="${cand_lines}  - content $chp:$chl — $chx"$'\n'
    fi
  done <<< "$content_cands"
fi

echo "== commit-check: $REPO =="
echo "staged: $staged file(s)"
if [ "$blocks" -gt 0 ]; then
  echo; echo "BLOCK ($blocks):"
  printf '%s' "$block_lines"
fi
if [ "$warns" -gt 0 ]; then
  echo; echo "WARN ($warns) — non-blocking, but must be shown to the user and judged by the agent in repo context:"
  printf '%s' "$warn_lines"
fi
if [ "$cands" -gt 0 ]; then
  echo; echo "CANDIDATES ($cands) — candidates for agent adjudication (report layer, never changes the exit code):"
  printf '%s' "$cand_lines"
  echo "  -> the agent must adjudicate every candidate above explicitly; state each decision (allow/deny) and its reason to the user — the script does not judge. An allow needs a reason; a deny rewrites the text and re-enters the gate."
fi
# Empty staging is a workflow error, not a pass — but only once the message
# scans have had their voice: with a blocked message the BLOCKED verdict below
# reports exit 1; with a clean message and nothing staged the gate would
# certify nothing, so fail closed on the precondition code instead.
if [ "$staged" -eq 0 ] && [ "$blocks" -eq 0 ]; then
  printf 'error: nothing staged in %s — the gate validates staged content; git add first, then re-run\n' "$REPO" >&2
  exit 3
fi

echo
if [ "$blocks" -gt 0 ]; then
  echo "== BLOCKED: $blocks blocking item(s) — fix and re-enter the gate; the gate has no bypass =="
  exit 1
fi
if [ "$cands" -gt 0 ]; then
  echo "== PASS ($warns warning(s); $cands candidate(s) listed above — agent adjudication, non-blocking) =="
else
  echo "== PASS ($warns warning(s)) =="
fi

# --commit mode: the ONLY writer path, reached strictly after a full PASS —
# the committed message is byte-identical to the gated one by construction.
if [ "$MODE" = "commit" ]; then
  git -C "$REPO" commit --cleanup=verbatim -m "$MSG" && \
    git -C "$REPO" log -1 --format='committed: %h %s'
fi
