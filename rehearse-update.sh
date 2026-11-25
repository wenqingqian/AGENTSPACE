#!/usr/bin/env bash
# Dev tool — repo root only, NOT part of the deployed plugin.
# Changelog-driven update rehearsal (MUST before every release that adds a
# changelog): builds a sandbox workspace from the PREVIOUS version's assets
# (`git archive <old-ref>`), runs it through the update scripts exactly as the
# update skill orchestrates them — preflight, 8a (update-assets.sh replace),
# the changelog's mechanical verbs (relocate / rewrite-path / prune), the
# AGENTS.md baseline sync when the changelog carries one, 8c markers,
# update-verify.sh, manifest-only commit — and checks convergence.
# On success writes the rehearsal record to versions/v<new>/rehearsal.md —
# verify-release [11] refuses a release without a PASSING record.
#
# Usage: bash rehearse-update.sh <old-ref> <new-version>
#   <old-ref>      any git ref whose assets carry the previous version
#                  (e.g. the previous release commit)
#   <new-version>  must match an existing versions/v<new>/CHANGELOG.md
#
# Changelog-driven switches:
#   `sync-agents-md` line      → the AGENTS.md sync runs here with the
#                                archive's agents-md-baseline.md (mechanical)
#   `Retired paths:` line      → the tokens feed update-verify.sh --retired
#   `bash …relocate|rewrite-path|prune…` lines → executed in the sandbox and
#                                their CHANGED paths join the manifest
#   `**AGENTS.md (step 8b — …` → a hand-written AGENTS.md text op (older
#                                changelogs; recognised by that bold
#                                instruction label, not by a backticked
#                                mention in prose): the record is written
#                                with 8b: MANUAL and the sandbox is kept —
#                                the agent executes the op per the changelog,
#                                re-verifies, and flips the line to PASS
#                                before the release.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OLD_REF="${1:-}"
NEW="${2:-}"
NEW="${NEW#v}"
[ -n "$OLD_REF" ] && [ -n "$NEW" ] || { echo "usage: rehearse-update.sh <old-ref> <new-version>" >&2; exit 1; }

VER_DIR="$ROOT/skills/agentspace-update/versions/v$NEW"
CL="$VER_DIR/CHANGELOG.md"
[ -f "$CL" ] || { echo "error: no changelog at versions/v$NEW/CHANGELOG.md" >&2; exit 1; }
git -C "$ROOT" rev-parse --verify "$OLD_REF" >/dev/null 2>&1 || { echo "error: unknown git ref: $OLD_REF" >&2; exit 1; }

US="$ROOT/skills/agentspace-update/scripts"
ASSETS="$ROOT/skills/agentspace-init/assets/agentspace"
SB="$(mktemp -d /tmp/as-rehearse-XXXXXX)"
KEEP=0
cleanup() { [ "$KEEP" -eq 1 ] || rm -rf "$SB"; }
trap cleanup EXIT
mkdir -p "$SB/project"
PROJ="$SB/project"
WS="$PROJ/AGENTSPACE"
TODAY="$(date +%F)"
GITC=(git -c user.name=rehearsal -c user.email=rehearsal@local)

echo "== changelog-driven update rehearsal: v$NEW (old-ref $OLD_REF) =="

# --- 1) sandbox: previous-version workspace from git archive ---------------
echo "== 1/9 sandbox: previous-version assets from git archive =="
git -C "$ROOT" archive "$OLD_REF" skills/agentspace-init/assets/agentspace | tar -x -C "$SB" 2>/dev/null
[ -f "$SB/skills/agentspace-init/assets/agentspace/scripts/lib.sh" ] \
  || { echo "error: old-ref assets not extractable (does $OLD_REF carry the assets tree?)" >&2; exit 1; }
cp -R "$SB/skills/agentspace-init/assets/agentspace/." "$WS/"
rm -rf "$SB/skills"
OLD_VER="$(grep -o '"version": "[^"]*"' "$WS/.agentspace-version.json" | head -1 | grep -o '[0-9.]*')"
[ "$OLD_VER" != "$NEW" ] || { echo "error: old-ref assets already carry v$NEW — pick the previous version's ref" >&2; exit 1; }
echo "  old workspace version: v$OLD_VER"
"${GITC[@]}" -C "$WS" init -q -b main
"${GITC[@]}" -C "$WS" add -A >/dev/null 2>&1
"${GITC[@]}" -C "$WS" commit -qm "chore: initialize AGENTSPACE workspace (rehearsal)" >/dev/null 2>&1 || true
TAG="pre-update-v$OLD_VER"
"${GITC[@]}" -C "$WS" tag "$TAG"

# --- 2) changelog analysis ---------------------------------------------------
echo "== 2/9 changelog analysis (Migration sections) =="
NBLOCKS="$(grep -c '^### ' "$CL" || true)"
N8A="$(grep -c "handled by step 8a" "$CL" || true)"
echo "  $NBLOCKS change blocks, $N8A 8a-covered Migration items"
# The sync instruction is a command line of its own (it starts with `bash`);
# prose that merely names the verb does not count.
if grep -Eq '^bash .*sync-agents-md --baseline' "$CL"; then
  HAS_SYNC=yes
  BASELINE="$VER_DIR/agents-md-baseline.md"
  [ -f "$BASELINE" ] || { echo "error: changelog carries a sync line but versions/v$NEW/agents-md-baseline.md is missing" >&2; exit 1; }
  echo "  [sync] changelog carries an AGENTS.md sync — baseline: $(basename "$BASELINE")"
else
  HAS_SYNC=no
  echo "  sync: none (AGENTS.md unchanged by this changelog)"
fi
# The hand-written op is recognised by its instruction label: bold text that
# opens a Migration item (`**AGENTS.md (step 8b — …`, with or without a list
# marker in front, e.g. `- **Migration** (**AGENTS.md (step 8b — …`). A
# backticked mention in prose describes the mechanism and is not an op.
if grep -Eq '(^|[^`])\*\*AGENTS\.md \(step 8b — ' "$CL"; then
  HAS_8B=yes
  echo "  [8b] changelog has a hand-written AGENTS.md text op — agent MUST execute it in"
  echo "       $WS per the changelog, then flip the 8b line to PASS in the record."
else
  HAS_8B=no
  echo "  8b: none (no hand-written AGENTS.md text op)"
fi
RETIRED="$(sed -n 's/^Retired paths:[[:space:]]*//p' "$CL" 2>/dev/null | grep -o '`[^`]*`' | tr -d '`' || true)"
RET_ARGS=()
if [ -n "$RETIRED" ]; then
  RET_ARGS=(--retired)
  while IFS= read -r t; do [ -n "$t" ] && RET_ARGS+=("$t"); done <<< "$RETIRED"
  echo "  retired paths: ${#RET_ARGS[@]} - 1 token(s) feeding the reference checks"
fi
# Mechanical steps are mandatorily spelled as script verbs (DEVELOPMENT.md
# rule 7): every such line in the changelog is executed in the sandbox below —
# a rehearsal that never ran the migration's verbs proves nothing.
VERB_LINES="$(grep -E '^bash .*(relocate|rewrite-path|prune) ' "$CL" 2>/dev/null || true)"
SYNCED_ARGS=()

ok() { echo "  ✓ $*"; }
bad() { echo "  ✗ $*"; PASS=0; }
PASS=1
MANIFEST=()

# --- 3) preflight -------------------------------------------------------------
echo "== 3/9 preflight (update-preflight.sh) =="
PF_OUT="$(bash "$US/update-preflight.sh" "$PROJ" "$NEW" 2>&1 || true)"
printf '%s\n' "$PF_OUT" | grep -E '^(current_version|direction|chain|will_change|gitignore_user_lines|warn|blocked):' | sed 's/^/  /'
if printf '%s\n' "$PF_OUT" | grep -qx 'PREFLIGHT: GO'; then ok "preflight GO"; else bad "preflight did not return GO"; fi

# --- 4) 8a: managed files through the script ---------------------------------
echo "== 4/9 apply 8a (update-assets.sh replace) =="
A8_OUT="$(bash "$US/update-assets.sh" "$PROJ" replace 2>&1 || true)"
N_REPL="$(printf '%s\n' "$A8_OUT" | grep -c '^replaced ' || true)"
N_SAME="$(printf '%s\n' "$A8_OUT" | grep -c '^same ' || true)"
GI_LINES="$(printf '%s\n' "$A8_OUT" | sed -n 's/^gitignore_user_lines: //p' | head -1)"
echo "  replaced: $N_REPL, unchanged: $N_SAME, .gitignore user lines kept: ${GI_LINES:-0}"
while IFS= read -r p; do [ -n "$p" ] && MANIFEST+=("$p"); done <<< "$(printf '%s\n' "$A8_OUT" | sed -n 's/^CHANGED //p')"
if [ "$N_REPL" -gt 0 ] || [ "$N_SAME" -gt 0 ]; then ok "managed files installed"; else bad "update-assets.sh replace produced no file results"; fi

# --- 5) mechanical verbs from the changelog -----------------------------------
echo "== 5/9 changelog mechanical verbs (relocate / rewrite-path / prune) =="
N_VERBS=0
if [ -n "$VERB_LINES" ]; then
  echo "== verbs =="
  while IFS= read -r vl; do
    [ -n "$vl" ] || continue
    N_VERBS=$((N_VERBS + 1))
    vr="$(printf '%s' "$vl" | sed "s|\$PLUGIN_ROOT|$ROOT|g; s|\$PROJECT_ROOT|$PROJ|g")"
    echo "  \$ $vr"
    VB_RC=0
    VB_OUT="$(eval "$vr" 2>&1)" || VB_RC=$?
    printf '%s\n' "$VB_OUT" | sed 's/^/    /'
    if [ "$VB_RC" -ne 0 ]; then
      bad "verb failed (exit $VB_RC): $vr"
      continue
    fi
    if ! printf '%s\n' "$VB_OUT" | grep -Eq '^(CHANGED |already |nothing)'; then
      bad "verb produced no CHANGED/already/nothing result: $vr"
      continue
    fi
    while IFS= read -r cp; do
      [ -n "$cp" ] && MANIFEST+=("$cp")
    done <<< "$(printf '%s\n' "$VB_OUT" | sed -n 's/^CHANGED //p')"
  done <<< "$VERB_LINES"
else
  echo "  skipped (no mechanical verb lines in this changelog)"
fi

# --- 6) AGENTS.md baseline sync ----------------------------------------------
echo "== 6/9 AGENTS.md sync =="
if [ "$HAS_SYNC" = yes ]; then
  SY_OUT="$(bash "$US/update-assets.sh" "$PROJ" sync-agents-md --baseline "$BASELINE" 2>&1 || true)"
  printf '%s\n' "$SY_OUT" | grep -E '^agents_md_' | sed 's/^/  /'
  if printf '%s\n' "$SY_OUT" | grep -qx 'CHANGED AGENTS.md' || [ -z "$(printf '%s\n' "$SY_OUT" | grep '^error:')" ]; then
    ok "AGENTS.md synced"
  else
    bad "AGENTS.md sync failed"; printf '%s\n' "$SY_OUT" | grep '^error:' | sed 's/^/  /'
  fi
  MANIFEST+=(AGENTS.md)
else
  echo "  skipped (no sync line in this changelog)"
fi

# --- 7) 8c: version markers ---------------------------------------------------
echo "== 7/9 apply 8c (update-version.sh + architecture.json) =="
bash "$US/update-version.sh" "$PROJ" "$NEW" >/dev/null
cp "$VER_DIR/architecture.json" "$WS/.agentspace-architecture.json"
MANIFEST+=(.agentspace-version.json .agentspace-architecture.json)

# --- 8) verification (read-only) ----------------------------------------------
echo "== 8/9 verification (update-verify.sh) =="
if [ "$HAS_SYNC" = yes ]; then SYNCED_ARGS=(--synced "$BASELINE"); fi
VF_OUT="$(bash "$US/update-verify.sh" "$PROJ" "$NEW" "$TAG" ${RET_ARGS[@]+"${RET_ARGS[@]}"} ${SYNCED_ARGS[@]+"${SYNCED_ARGS[@]}"} 2>&1 || true)"
printf '%s\n' "$VF_OUT" | grep -E '^(managed_files|managed_mismatch|agents_md_user_sections|agents_md_heading_renamed|agents_md_new_section|new_broken_links|retired_refs|retired_ref_immutable|doctor):' | sed 's/^/  /'
N_DRIFT="$(printf '%s\n' "$VF_OUT" | grep -c '^managed_drift: ' || true)"
echo "  managed AGENTS.md drift lines (informational): $N_DRIFT"
if printf '%s\n' "$VF_OUT" | grep -qx 'VERIFY: PASS'; then ok "VERIFY: PASS"; else bad "VERIFY: FAIL"; printf '%s\n' "$VF_OUT" | grep -E '^(verify_fail|new_broken_link|retired_ref):' | sed 's/^/  /'; fi

# --- 9) manifest-only commit + convergence -----------------------------------
echo "== 9/9 manifest-only commit + convergence =="
"${GITC[@]}" -C "$WS" add -- "${MANIFEST[@]}" >/dev/null 2>&1
# Every path git reports must be in the manifest: a staged manifest entry shows
# as "M " (index column set, worktree column blank) and is expected; anything
# unstaged, untracked or outside the manifest is not. --untracked-files=all so
# a status.showUntrackedFiles=no config cannot hide a path from this check.
LEFT=""
while IFS= read -r line; do
  [ -n "$line" ] || continue
  p="$(printf '%s' "$line" | cut -c4-)"
  case "$p" in *" -> "*) p="${p##* -> }" ;; esac
  in_manifest=0
  for m in "${MANIFEST[@]}"; do
    case "$p" in "$m"|"$m"/*) in_manifest=1 ;; esac
  done
  staged_only=0
  case "$line" in
    '?? '*) ;;
    [MADRC]' '*) staged_only=1 ;;
  esac
  if [ "$in_manifest" -eq 1 ] && [ "$staged_only" -eq 1 ]; then continue; fi
  LEFT="${LEFT}${line}"$'\n'
done <<< "$("${GITC[@]}" -C "$WS" status --porcelain --untracked-files=all 2>/dev/null || true)"
if [ -n "$LEFT" ]; then
  bad "paths outside the manifest (or not fully staged) after staging:"; printf '%s\n' "$LEFT" | sed 's/^/    /'
fi
"${GITC[@]}" -C "$WS" commit -qm "update: rehearsal v$OLD_VER → v$NEW" >/dev/null 2>&1 || true

grep -q '"version": "'"$NEW"'"' "$WS/.agentspace-version.json" && ok "version.json → v$NEW" || bad "version.json != v$NEW"
grep -q '"installedAt"' "$WS/.agentspace-version.json" && ok "installedAt preserved" || bad "installedAt missing"
grep -q '"lastUpdatedAt": "'"$TODAY"'"' "$WS/.agentspace-version.json" && ok "lastUpdatedAt = today" || bad "lastUpdatedAt != today"
grep -q '"version": "'"$NEW"'"' "$WS/.agentspace-architecture.json" && ok "architecture.json → v$NEW" || bad "architecture.json != v$NEW"
diff -rq "$ASSETS/scripts" "$WS/scripts" >/dev/null 2>&1 && ok "scripts byte-identical to assets" || bad "scripts differ from assets"
DR="$(bash "$WS/scripts/doctor.sh" 2>/dev/null | tail -1 || true)"
if [ "$DR" = "Workspace consistent ✓" ]; then ok "doctor green"; else bad "doctor: $DR"; fi
# Capture the whole output before grepping: `bash ... | grep -q` closes the pipe
# early and status.sh dies of SIGPIPE under pipefail (grep -q SIGPIPE).
ST_OUT="$(bash "$WS/scripts/status.sh" "$NEW" 2>/dev/null || true)"
if printf '%s' "$ST_OUT" | grep -qF "# AGENTSPACE Status"; then
  ok "status.sh renders"
else
  bad "status.sh failed to render"
fi

# --- record ------------------------------------------------------------------
RECORD="$VER_DIR/rehearsal.md"
if [ "$PASS" -eq 1 ]; then
  if [ "$HAS_8B" = yes ]; then
    RESULT_LINE="PENDING-8B — agent 按 changelog 在保留的沙箱执行 8b 并验证后, 将本行改为 PASS"
  else
    RESULT_LINE="PASS"
  fi
  {
    echo "# Changelog-driven update rehearsal — v$NEW"
    echo
    echo "Date: $TODAY"
    echo "Old ref: $OLD_REF (workspace v$OLD_VER)"
    echo "Changelog: versions/v$NEW/CHANGELOG.md ($NBLOCKS change blocks, $N8A 8a-covered)"
    echo "Preflight: PASS (update-preflight.sh → GO)"
    echo "8a: PASS (update-assets.sh replace — $N_REPL replaced, $N_SAME unchanged; .gitignore user lines kept: ${GI_LINES:-0})"
    if [ "$N_VERBS" -gt 0 ]; then
      echo "Mechanical verbs: PASS ($N_VERBS relocate/rewrite-path/prune line(s) executed in the sandbox)"
    else
      echo "Mechanical verbs: N/A (no relocate/rewrite-path/prune line in this changelog)"
    fi
    if [ "$HAS_SYNC" = yes ]; then
      echo "AGENTS.md sync: PASS (update-assets.sh sync-agents-md with the archive baseline)"
    else
      echo "AGENTS.md sync: N/A (no sync line in this changelog)"
    fi
    if [ "$HAS_8B" = yes ]; then
      echo "8b: MANUAL — agent executed the hand-written AGENTS.md text op per the changelog and flipped this line to PASS"
    else
      echo "8b: N/A (no hand-written AGENTS.md text op)"
    fi
    echo "8c: PASS (version markers + architecture.json)"
    echo "Verification: PASS (update-verify.sh → VERIFY: PASS; managed drift lines: $N_DRIFT)"
    echo "Convergence: PASS (manifest-only commit, scripts byte-identical, doctor green, status renders)"
    echo "Result: $RESULT_LINE"
  } > "$RECORD"
  echo "== record written: ${RECORD#$ROOT/}"
  if [ "$HAS_8B" = yes ]; then
    KEEP=1
    echo "== rehearsal PASS (v$OLD_VER → v$NEW); 8b 待 agent 执行:"
    echo "   sandbox kept at: $WS"
    echo "   execute the AGENTS.md text op per the changelog, then flip"
    echo "   'Result: PENDING-8B' to 'Result: PASS' in ${RECORD#$ROOT/}"
  else
    echo "== rehearsal PASS (v$OLD_VER → v$NEW)"
  fi
  exit 0
else
  echo "== rehearsal FAILED — fix and re-run"
  exit 1
fi
