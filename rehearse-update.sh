#!/usr/bin/env bash
# Dev tool — repo root only, NOT part of the deployed plugin.
# Changelog-driven update rehearsal (MUST before every release that adds a
# changelog): builds sandbox workspaces at the PREVIOUS version by running
# that version's own init scripts (`git archive <old-ref>`), runs them through
# the update scripts exactly as the update skill orchestrates them — preflight,
# rollback tag, 8a (update-assets.sh replace), the changelog's mechanical
# verbs (relocate / rewrite-path / prune), the AGENTS.md baseline sync when
# the changelog carries one, 8c markers, update-verify.sh, manifest-only
# commit — and checks convergence.
# On success writes the rehearsal record to versions/v<new>/rehearsal.md —
# verify-release [11] refuses a release without a PASSING record.
#
# Usage: bash rehearse-update.sh <old-ref> <new-version>
#   <old-ref>      any git ref whose assets carry the previous version
#                  (e.g. the previous release commit)
#   <new-version>  must match an existing versions/v<new>/CHANGELOG.md
#
# Paths, each in its own sandbox:
#   full   a full workspace at the old version — always run
#   light  a light workspace expanding to full — run when the old ref carries
#          the light assets and the changelog needs no hand-written 8b op; its
#          AGENTS.md sync is the changelog's sync line, or the expansion sync
#          with the workspace version's archived light asset when the changelog
#          carries none
#
# A changelog that carries a sync line is rehearsed against a lived-in
# workspace: marker lines ("canaries") go into every user-owned and every
# plugin-managed section, into the preamble and into a custom section before
# the update, and must all come through — user text unchanged, the added
# lines inside the section the plugin renamed them to.
#
# Changelog-driven switches:
#   `sync-agents-md` line      → the AGENTS.md sync runs here with every
#                                baseline the line names (mechanical)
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
TODAY="$(date +%F)"
GITC=(git -c user.name=rehearsal -c user.email=rehearsal@local)
PASS=1
RECORD=()
FULL_WS=""

ok() { echo "  ✓ $*"; }
bad() { echo "  ✗ $*"; PASS=0; }

echo "== changelog-driven update rehearsal: v$NEW (old-ref $OLD_REF) =="

# --- 1) the old version's skills tree ----------------------------------------
mkdir -p "$SB/old"
git -C "$ROOT" archive "$OLD_REF" skills | tar -x -C "$SB/old"
OLD_FULL_INIT="$SB/old/skills/agentspace-init/scripts/init-agentspace.sh"
OLD_LIGHT_INIT="$SB/old/skills/agentspace-init-light/scripts/init-agentspace-light.sh"
[ -f "$OLD_FULL_INIT" ] || { echo "error: old-ref assets not extractable (does $OLD_REF carry skills/agentspace-init?)" >&2; exit 1; }
HAS_LIGHT=no
[ -f "$OLD_LIGHT_INIT" ] && HAS_LIGHT=yes

# --- 2) changelog analysis ----------------------------------------------------
echo "== 2/9 changelog analysis (Migration sections) =="
NBLOCKS="$(grep -c '^### ' "$CL" || true)"
N8A="$(grep -c "handled by step 8a" "$CL" || true)"
echo "  $NBLOCKS change blocks, $N8A 8a-covered Migration items"
# The sync instruction is a command line of its own (it starts with `bash`,
# after whatever indentation its list item carries); prose that merely names
# the verb does not count. Every --baseline of the executing line (the one
# without --dry-run) is a baseline of this release.
HAS_SYNC=no
BASELINE_FILES=()
SYNC_LINES="$(grep -E '^[[:space:]]*bash .*sync-agents-md --baseline' "$CL" | sed 's/^[[:space:]]*//' || true)"
if [ -n "$SYNC_LINES" ]; then
  HAS_SYNC=yes
  SYNC_EXEC="$(printf '%s\n' "$SYNC_LINES" | grep -v -- '--dry-run' | head -1 || true)"
  [ -n "$SYNC_EXEC" ] || { echo "error: the changelog carries only a --dry-run sync line" >&2; exit 1; }
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    b="${b//\$PLUGIN_ROOT/$ROOT}"
    [ -f "$b" ] || { echo "error: the sync line names a baseline that does not exist: $b" >&2; exit 1; }
    BASELINE_FILES+=("$b")
  done <<< "$(printf '%s\n' "$SYNC_EXEC" | sed 's/.*sync-agents-md//' | grep -o -- '--baseline [^ ]*' \
          | sed 's/^--baseline //; s/^"//; s/"$//' || true)"
  [ "${#BASELINE_FILES[@]}" -gt 0 ] || { echo "error: the sync line names no --baseline file" >&2; exit 1; }
  BASE_NAMES=""
  for b in ${BASELINE_FILES[@]+"${BASELINE_FILES[@]}"}; do BASE_NAMES="$BASE_NAMES $(basename "$b")"; done
  echo "  [sync] changelog carries an AGENTS.md sync — baselines:${BASE_NAMES}"
else
  echo "  sync: none (AGENTS.md unchanged by this changelog)"
fi
# The hand-written op is recognised by its instruction label: bold text that
# opens a Migration item (`**AGENTS.md (step 8b — …`, with or without a list
# marker in front, e.g. `- **Migration** (**AGENTS.md (step 8b — …`). A
# backticked mention in prose describes the mechanism and is not an op.
if grep -Eq '(^|[^`])\*\*AGENTS\.md \(step 8b — ' "$CL"; then
  HAS_8B=yes
  echo "  [8b] changelog has a hand-written AGENTS.md text op — agent MUST execute it in"
  echo "       the kept sandbox per the changelog, then flip the 8b line to PASS in the record."
else
  HAS_8B=no
  echo "  8b: none (no hand-written AGENTS.md text op)"
fi
# The line is a sub-item of the changelog's verification step, so it is
# indented: match it with its indentation, not at column 0.
RETIRED="$(sed -n 's/^[[:space:]]*Retired paths:[[:space:]]*//p' "$CL" 2>/dev/null | grep -o '`[^`]*`' | tr -d '`' || true)"
RET_ARGS=()
N_RETIRED=0
if [ -n "$RETIRED" ]; then
  RET_ARGS=(--retired)
  while IFS= read -r t; do
    if [ -n "$t" ]; then RET_ARGS+=("$t"); fi
  done <<< "$RETIRED"
  N_RETIRED=$((${#RET_ARGS[@]} - 1))
fi
# A release that moves or retires a path carries a mapping table
# (DEVELOPMENT.md rule 8); a retired-path contract that parses to zero tokens is
# a dead check, and silence here is how a release ships unverified.
if [ "$N_RETIRED" -eq 0 ] && grep -qE '^[[:space:]]*\|[[:space:]]*(旧路径|Old path)[[:space:]]*\|' "$CL" 2>/dev/null; then
  bad "changelog carries a path mapping table but its \"Retired paths:\" line parsed to zero tokens — the reference census would not run"
fi
echo "  retired paths: $N_RETIRED token(s) feeding the reference checks"
# Mechanical steps are mandatorily spelled as script verbs (DEVELOPMENT.md
# rule 7): every such line in the changelog is executed in the sandboxes below
# — a rehearsal that never ran the migration's verbs proves nothing. The
# AGENTS.md sync runs BEFORE them: a path rewrite that came first would turn
# old managed lines into "workspace additions" that survive the sync, so a
# changelog must place its sync line ahead of its verb lines.
VERB_LINES="$(grep -E '^[[:space:]]*bash .*(seed|relocate|rewrite-path|retire-module|rename-schema|normalize-index|notes-migrate|refresh-note-index|plan-flatten|prune)([[:space:]]|$)' "$CL" 2>/dev/null | sed 's/^[[:space:]]*//' || true)"
SYNC_AT="$(awk '/^[[:space:]]*bash .*sync-agents-md --baseline/ { print NR; exit }' "$CL")"
if [ "$HAS_SYNC" = yes ] && [ -n "$VERB_LINES" ]; then
  VERB_AT="$(awk '/^[[:space:]]*bash .*(seed|relocate|rewrite-path|retire-module|rename-schema|normalize-index|notes-migrate|refresh-note-index|plan-flatten|prune)([[:space:]]|$)/ { print NR; exit }' "$CL")"
  if [ -n "$SYNC_AT" ] && [ -n "$VERB_AT" ] && [ "$SYNC_AT" -gt "$VERB_AT" ]; then
    bad "changelog places its AGENTS.md sync line (line $SYNC_AT) after a mechanical verb (line $VERB_AT) — the sync must come first (DEVELOPMENT.md rule 7)"
  fi
fi

# --- marker-line harness (only a sync-carrying changelog) ---------------------
# lineno<TAB>class<TAB>key<TAB>heading of every "## " heading of an AGENTS.md,
# classified by the update library's own rules.
classify() {  # <project-root> <agents-md> <out-file>
  UL_PROJECT_ROOT="$1" UL_TAB=$'\t' bash -c '
    . "$1/update-lib.sh"
    ul_md_headings "$2" | while IFS="$UL_TAB" read -r n h; do
      k="$(ul_heading_key "$h")"
      if ul_user_owned_key "$k"; then c=user; elif ul_state_key "$k"; then c=state; else c=managed; fi
      printf "%s\t%s\t%s\t%s\n" "$n" "$c" "$k" "$h"
    done
  ' _ "$US" "$2" > "$3"
}
# The light path always needs the marker harness: a light workspace expands
# through an AGENTS.md sync even when the changelog itself has no sync line.
if [ "$HAS_SYNC" = yes ] || [ "$HAS_LIGHT" = yes ]; then
  cat > "$SB/canary.py" <<'PY'
import sys

MARKER = "<!-- workspace additions kept by the update -->"
CUSTOM_HEADING = "## Canary Custom Section"


def lines_of(path):
    return open(path, encoding="utf-8").read().split("\n")


def table_of(path):
    return open(path, encoding="utf-8").read()


def sections(lines, table):
    """key -> {class, heading, start, end} (1-based, end included); the heading rows in order."""
    heads = [(int(n), "custom" if h == CUSTOM_HEADING else c, k, h)
             for n, c, k, h in (l.split("\t") for l in table.splitlines() if l)]
    out = {}
    for i, (n, c, k, h) in enumerate(heads):
        if k in out:
            continue
        end = heads[i + 1][0] - 1 if i + 1 < len(heads) else len(lines)
        out[k] = {"class": c, "heading": h, "start": n, "end": end}
    return out, heads


def canaries(lines):
    return [l for l in lines if "CANARY-" in l]


def inject(agents, table_path):
    lines = lines_of(agents)
    secs, heads = sections(lines, table_of(table_path))
    after = {}
    n = 0
    for s in secs.values():
        if s["class"] not in ("user", "managed"):
            continue
        n += 1
        j = s["end"]
        while j > s["start"] and lines[j - 1].strip() == "":
            j -= 1
        after.setdefault(j, []).append("- CANARY-%s:%d" % (s["class"].upper(), n))
    after.setdefault(1, []).append("> CANARY-PREAMBLE:1")
    last_start = heads[-1][0]
    out = []
    for i, line in enumerate(lines, 1):
        if i == last_start:
            out += [CUSTOM_HEADING, "", "- CANARY-CUSTOM:1", ""]
        out.append(line)
        out += after.get(i, [])
    open(agents, "w", encoding="utf-8").write("\n".join(out))
    print(n + 2)


def check(before, after, table_before, table_after, asset):
    errors = []
    old, new, ass = lines_of(before), lines_of(after), lines_of(asset)
    osec, _ = sections(old, table_of(table_before))
    nsec, nheads = sections(new, table_of(table_after))
    oc, nc = canaries(old), canaries(new)
    if len(oc) != len(nc):
        errors.append("marker lines: %d before the update, %d after" % (len(oc), len(nc)))
    if len(set(nc)) != len(nc):
        errors.append("a marker line appears more than once")
    if set(oc) - set(nc):
        errors.append("lost: " + ", ".join(sorted(set(oc) - set(nc))))
    if set(nc) - set(oc):
        errors.append("unexpected: " + ", ".join(sorted(set(nc) - set(oc))))

    def body(lines, s):
        return lines[s["start"]:s["end"]]

    def text(lines):
        return [l for l in lines if l.strip()]

    def marks(sec):
        return [l for l in body(old, sec) if "CANARY-" in l]

    asset_headings = set(l for l in ass if l.startswith("## "))
    for k, s in osec.items():
        t = nsec.get(k)
        if s["class"] == "custom":
            if t is None:
                errors.append("the custom section is gone")
            elif text(body(old, s)) != text(body(new, t)):
                errors.append("the custom section changed")
            continue
        if s["class"] == "user":
            # the plugin's guidance and placeholder inside the section follow
            # the asset; the marker line stands for the workspace's own lines
            if t is None:
                errors.append("user-owned section gone: " + s["heading"])
            elif marks(s) != [l for l in body(new, t) if "CANARY-" in l]:
                errors.append("user-owned section changed: " + s["heading"])
        elif s["class"] == "managed" and t is not None:
            b = body(new, t)
            if any("CANARY-" in l for l in b):
                if MARKER not in b:
                    errors.append("added lines kept without the marker in " + t["heading"])
                elif any("CANARY-" in l for l in b[:b.index(MARKER)]):
                    errors.append("an added line sits ahead of the marker in " + t["heading"])
            if t["heading"] == s["heading"] and t["heading"] not in asset_headings:
                errors.append("old heading spelling kept: " + t["heading"])
    if not any("CANARY-CUSTOM" in l for l in new):
        errors.append("the custom section marker line is gone")
    pre = new[:nheads[0][0] - 1]
    if "> CANARY-PREAMBLE:1" not in pre:
        errors.append("the preamble marker line is gone or moved into a section")
    asset_first = next(i for i, l in enumerate(ass, 1) if l.startswith("## "))
    asset_pre = text(ass[:asset_first - 1])
    if text(pre)[:len(asset_pre)] != asset_pre:
        errors.append("the asset preamble is not intact ahead of the preamble marker line")
    for e in errors:
        print(e)
    print("MARKERS %d" % len(nc))
    return 1 if errors else 0


if __name__ == "__main__":
    if sys.argv[1] == "inject":
        inject(sys.argv[2], sys.argv[3])
    else:
        sys.exit(check(*sys.argv[2:7]))
PY
fi

# --- one path: full, or light expanding to full ------------------------------
# Fills RECORD; PASS drops to 0 on any failed check.
run_path() {
  local kind="$1" label init
  local PROJ WS TAG OLD_VER="" PF_OUT A8_OUT SY_OUT VF_OUT DR ST_OUT LEFT="" line p m light_base="" in_bases=0
  local N_REPL=0 N_SAME=0 GI_LINES="" N_VERBS=0 N_DRIFT=0 N_EXP=0 n_can=0 can_rc=0 can_out="" base_rc=0 ex_out=""
  local VB_RC=0 VB_OUT="" staged=0 m_path="" EXP_BASE="" SYNC_MODE="" DID_SYNC=no
  local MANIFEST=() SYNCED_ARGS=() BASE_ARGS=() EXPANDED=()
  local rec_preflight="" rec_8a="" rec_verbs="" rec_sync="" rec_verify="" rec_conv="" rec_canary=""

  if [ "$kind" = light ]; then label="light → full"; init="$OLD_LIGHT_INIT"; else label="full"; init="$OLD_FULL_INIT"; fi
  echo
  echo "================ path: $label ================"
  PROJ="$SB/$kind/project"
  WS="$PROJ/AGENTSPACE"
  TAG="pre-update-v"
  mkdir -p "$PROJ"

  # 1) the sandbox is the mechanical output of the old version's own init
  echo "== 1/9 sandbox: previous-version workspace (old ref's own $kind init) =="
  if ! (cd "$PROJ" && bash "$init" >"$SB/$kind.init.log" 2>&1); then
    bad "$label: the old init script failed"; sed 's/^/    /' "$SB/$kind.init.log"; return 0
  fi
  OLD_VER="$(grep -o '"version": "[^"]*"' "$WS/.agentspace-version.json" | head -1 | grep -o '[0-9.]*')"
  if [ -z "$OLD_VER" ] || [ "$OLD_VER" = "$NEW" ]; then
    bad "$label: old-ref assets carry version '${OLD_VER:-<none>}' — pick the previous version's ref"; return 0
  fi
  TAG="pre-update-v$OLD_VER"
  echo "  old workspace version: v$OLD_VER"
  if [ "$kind" = full ]; then FULL_WS="$WS"; fi

  # marker lines: the workspace a real project has after some use (every
  # path whose AGENTS.md goes through a sync)
  if [ "$HAS_SYNC" = yes ] || [ "$kind" = light ]; then
    classify "$PROJ" "$WS/AGENTS.md" "$SB/$kind/table.before"
    if ! n_can="$(python3 "$SB/canary.py" inject "$WS/AGENTS.md" "$SB/$kind/table.before")"; then
      bad "$label: placing the marker lines failed"; return 0
    fi
    "${GITC[@]}" -C "$WS" add -- AGENTS.md
    "${GITC[@]}" -C "$WS" commit -qm "chore: rehearsal marker lines" >/dev/null
    echo "  marker lines placed: $n_can"
    # the state the update starts from, and its classification: the marker
    # section is the workspace's own, not a plugin section the update library
    # has never heard of
    git -C "$WS" show HEAD:AGENTS.md > "$SB/$kind/AGENTS.before.md"
    classify "$PROJ" "$SB/$kind/AGENTS.before.md" "$SB/$kind/table.before"
  fi

  # 3) preflight, doctor baseline, rollback tag (6.1)
  echo "== 3/9 preflight (update-preflight.sh) =="
  PF_OUT="$(bash "$US/update-preflight.sh" "$PROJ" "$NEW" 2>&1 || true)"
  printf '%s\n' "$PF_OUT" | grep -E '^(current_version|direction|chain|edition|will_change|gitignore_user_lines|warn|blocked):' | sed 's/^/  /'
  if printf '%s\n' "$PF_OUT" | grep -qx 'PREFLIGHT: GO'; then
    ok "preflight GO"; rec_preflight="Preflight: PASS (update-preflight.sh → GO)"
  else
    bad "preflight did not return GO"; rec_preflight="Preflight: FAIL (update-preflight.sh did not return GO)"
  fi
  base_rc=0
  bash "$WS/scripts/doctor.sh" >/dev/null 2>&1 || base_rc=$?
  echo "  doctor baseline (read-only, before the update): exit $base_rc"
  "${GITC[@]}" -C "$WS" tag "$TAG"

  # 6.2) light workspace: expansion before anything else
  if [ "$kind" = light ]; then
    echo "== 6.2/9 light workspace expansion (update-assets.sh expand-light) =="
    bash "$US/update-assets.sh" "$PROJ" expand-light --dry-run >"$SB/$kind.expand-dry.log" 2>&1 || { bad "$label: expand-light --dry-run failed"; sed 's/^/    /' "$SB/$kind.expand-dry.log"; return 0; }
    if ! ex_out="$(bash "$US/update-assets.sh" "$PROJ" expand-light 2>&1)"; then
      bad "$label: expand-light failed"; printf '%s\n' "$ex_out" | grep '^error:' | sed 's/^/    /'; return 0
    fi
    EXPANDED=($(printf '%s\n' "$ex_out" | sed -n 's/^CHANGED //p'))
    for p in ${EXPANDED[@]+"${EXPANDED[@]}"}; do MANIFEST+=("$p"); done
    N_EXP="${#EXPANDED[@]}"
    ok "expanded ($N_EXP paths created)"
  fi

  # 4) 8a: managed files through the script
  echo "== 4/9 apply 8a (update-assets.sh replace) =="
  A8_OUT="$(bash "$US/update-assets.sh" "$PROJ" replace 2>&1 || true)"
  N_REPL="$(printf '%s\n' "$A8_OUT" | grep -c '^replaced ' || true)"
  N_SAME="$(printf '%s\n' "$A8_OUT" | grep -c '^same ' || true)"
  GI_LINES="$(printf '%s\n' "$A8_OUT" | sed -n 's/^gitignore_user_lines: //p' | head -1)"
  echo "  replaced: $N_REPL, unchanged: $N_SAME, .gitignore user lines kept: ${GI_LINES:-0}"
  while IFS= read -r p; do [ -n "$p" ] && MANIFEST+=("$p") || true; done <<< "$(printf '%s\n' "$A8_OUT" | sed -n 's/^CHANGED //p')"
  if [ "$N_REPL" -gt 0 ] || [ "$N_SAME" -gt 0 ]; then
    ok "managed files installed"
  else
    bad "update-assets.sh replace produced no file results"
  fi
  rec_8a="8a: PASS (update-assets.sh replace — $N_REPL replaced, $N_SAME unchanged; .gitignore user lines kept: ${GI_LINES:-0})"

  # 5) AGENTS.md baseline sync: the changelog's sync line, or — for a light
  # workspace in a chain without one — the expansion sync with the light asset
  # of the workspace's own version
  echo "== 5/9 AGENTS.md sync =="
  # The light path runs the changelog's own sync line, so that line must name
  # this release's light baseline too: one naming only the full asset would
  # leave every light workspace on stale light text, and the rehearsal would
  # pass it.
  if [ "$kind" = light ] && [ "$HAS_SYNC" = yes ]; then
    light_base="$ROOT/skills/agentspace-update/versions/v$OLD_VER/agents-md-light.md"
    in_bases=0
    for b in ${BASELINE_FILES[@]+"${BASELINE_FILES[@]}"}; do
      if [ "$b" = "$light_base" ]; then in_bases=1; fi
    done
    if [ "$in_bases" -eq 1 ]; then
      ok "sync line names the light baseline (versions/v$OLD_VER/agents-md-light.md)"
    else
      bad "the sync line does not name the light baseline versions/v$OLD_VER/agents-md-light.md — light workspaces would keep stale light text"
    fi
  fi
  if [ "$HAS_SYNC" = yes ]; then
    for b in ${BASELINE_FILES[@]+"${BASELINE_FILES[@]}"}; do
      BASE_ARGS+=(--baseline "$b")
      SYNCED_ARGS+=(--synced "$b")
    done
    SYNC_MODE=changelog
  elif [ "$kind" = light ]; then
    EXP_BASE="$ROOT/skills/agentspace-update/versions/v$OLD_VER/agents-md-light.md"
    if [ -f "$EXP_BASE" ]; then
      BASE_ARGS=(--baseline "$EXP_BASE")
      SYNCED_ARGS+=(--synced "$EXP_BASE")
      SYNC_MODE=expansion
      echo "  no sync line in this changelog — expansion sync with versions/v$OLD_VER/agents-md-light.md"
    else
      bad "light workspace at v$OLD_VER in a chain without a sync line: versions/v$OLD_VER/agents-md-light.md is missing, so AGENTS.md cannot be brought to the full shape"
    fi
  fi
  if [ "$SYNC_MODE" != "" ]; then
    DID_SYNC=yes
    SY_OUT="$(bash "$US/update-assets.sh" "$PROJ" sync-agents-md ${BASE_ARGS[@]+"${BASE_ARGS[@]}"} 2>&1 || true)"
    printf '%s\n' "$SY_OUT" | grep -E '^agents_md_' | sed 's/^/  /'
    if [ -z "$(printf '%s\n' "$SY_OUT" | grep '^error:')" ] && { printf '%s\n' "$SY_OUT" | grep -qx 'CHANGED AGENTS.md' || printf '%s\n' "$SY_OUT" | grep -qx 'same AGENTS.md'; }; then
      ok "AGENTS.md synced"
    else
      bad "AGENTS.md sync failed"; printf '%s\n' "$SY_OUT" | grep '^error:' | sed 's/^/  /'
    fi
    MANIFEST+=(AGENTS.md)
  else
    echo "  skipped (no sync line in this changelog)"
  fi

  # 6) mechanical verbs from the changelog
  echo "== 6/9 changelog mechanical verbs (seed / relocate / rewrite-path / retire-module / rename-schema / normalize-index / notes-migrate / refresh-note-index / plan-flatten / prune) =="
  if [ -n "$VERB_LINES" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      N_VERBS=$((N_VERBS + 1))
      line="${line//\$PLUGIN_ROOT/$ROOT}"
      line="${line//\$PROJECT_ROOT/$PROJ}"
      echo "  \$ $line"
      VB_RC=0
      VB_OUT="$(eval "$line" 2>&1)" || VB_RC=$?
      printf '%s\n' "$VB_OUT" | sed 's/^/    /'
      if [ "$VB_RC" -ne 0 ]; then
        bad "verb failed (exit $VB_RC): $line"
        continue
      fi
      if ! printf '%s\n' "$VB_OUT" | grep -Eq '^(CHANGED |created |already |nothing$|retired |kept |relocated |rewritten |pruned )'; then
        bad "verb produced no result line (created/already/nothing/retired/kept): $line"
        continue
      fi
      while IFS= read -r p; do [ -n "$p" ] && MANIFEST+=("$p") || true; done <<< "$(printf '%s\n' "$VB_OUT" | sed -n 's/^CHANGED //p')"
    done <<< "$VERB_LINES"
  else
    echo "  skipped (no mechanical verb lines in this changelog)"
  fi

  # 7) 8c: version markers
  echo "== 7/9 apply 8c (update-version.sh + architecture.json) =="
  bash "$US/update-version.sh" "$PROJ" "$NEW" >/dev/null
  cp "$VER_DIR/architecture.json" "$WS/.agentspace-architecture.json"
  MANIFEST+=(.agentspace-version.json .agentspace-architecture.json)

  # 8) verification (read-only)
  echo "== 8/9 verification (update-verify.sh) =="
  VF_OUT="$(bash "$US/update-verify.sh" "$PROJ" "$NEW" "$TAG" ${RET_ARGS[@]+"${RET_ARGS[@]}"} ${SYNCED_ARGS[@]+"${SYNCED_ARGS[@]}"} 2>&1 || true)"
  printf '%s\n' "$VF_OUT" | grep -E '^(managed_files|managed_mismatch|agents_md_user_sections|agents_md_sections_preserved|agents_md_heading_renamed|new_broken_links|retired_refs|doctor):' | sed 's/^/  /'
  N_DRIFT="$(printf '%s\n' "$VF_OUT" | grep -c '^managed_drift: ' || true)"
  echo "  managed AGENTS.md drift lines (informational): $N_DRIFT"
  if printf '%s\n' "$VF_OUT" | grep -qx 'VERIFY: PASS'; then
    ok "VERIFY: PASS"
  else
    bad "VERIFY: FAIL"; printf '%s\n' "$VF_OUT" | grep -E '^(verify_fail|new_broken_link|retired_ref):' | sed 's/^/    /'
  fi
  rec_verify="Verification: $(printf '%s\n' "$VF_OUT" | grep -qx 'VERIFY: PASS' && echo PASS || echo FAIL) (update-verify.sh → VERIFY: $(printf '%s\n' "$VF_OUT" | grep -qx 'VERIFY: PASS' && echo PASS || echo FAIL); retired tokens: $N_RETIRED; managed drift lines: $N_DRIFT)"

  # 8b) the marker lines come through
  if [ "$DID_SYNC" = yes ]; then
    echo "== 8b/9 marker lines =="
    classify "$PROJ" "$WS/AGENTS.md" "$SB/$kind/table.after"
    can_rc=0
    can_out="$(python3 "$SB/canary.py" check "$SB/$kind/AGENTS.before.md" "$WS/AGENTS.md" "$SB/$kind/table.before" "$SB/$kind/table.after" "$ASSETS/AGENTS.md" 2>&1)" || can_rc=$?
    if [ "$can_rc" -eq 0 ] && printf '%s\n' "$can_out" | grep -qx "MARKERS $n_can"; then
      ok "marker lines: $n_can placed, $n_can kept"
    else
      bad "marker lines did not all come through"; printf '%s\n' "$can_out" | grep -v '^MARKERS ' | sed 's/^/    /'
    fi
    rec_canary="Marker lines: $( [ "$can_rc" -eq 0 ] && echo PASS || echo FAIL ) ($n_can lines in user-owned and managed sections, the preamble and a custom section; all kept)"
  fi

  # 9) manifest-only commit + convergence
  echo "== 9/9 manifest-only commit + convergence =="
  "${GITC[@]}" -C "$WS" add -- ${MANIFEST[@]+"${MANIFEST[@]}"} >/dev/null 2>&1
  # Every path git reports must be in the manifest: a staged manifest entry shows
  # as "M " (index column set, worktree column blank) and is expected; anything
  # unstaged, untracked or outside the manifest is not. --untracked-files=all so
  # a status.showUntrackedFiles=no config cannot hide a path from this check.
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    p="$(printf '%s' "$line" | cut -c4-)"
    case "$p" in *" -> "*) p="${p##* -> }" ;; esac
    m=0
    for m_path in ${MANIFEST[@]+"${MANIFEST[@]}"}; do
      case "$p" in "$m_path"|"$m_path"/*) m=1 ;; esac
    done
    case "$line" in
      [MADRC]' '*) staged=1 ;;
      *) staged=0 ;;
    esac
    if [ "$m" -eq 1 ] && [ "$staged" -eq 1 ]; then continue; fi
    LEFT="${LEFT}${line}"$'\n'
  done <<< "$("${GITC[@]}" -C "$WS" status --porcelain --untracked-files=all 2>/dev/null || true)"
  if [ -n "$LEFT" ]; then
    bad "paths outside the manifest (or not fully staged) after staging:"; printf '%s\n' "$LEFT" | sed 's/^/    /'
  fi
  "${GITC[@]}" -C "$WS" commit -qm "update: rehearsal v$OLD_VER → v$NEW" >/dev/null 2>&1 || true

  CONV_OK=1
  grep -q '"version": "'"$NEW"'"' "$WS/.agentspace-version.json" || { bad "version.json != v$NEW"; CONV_OK=0; }
  grep -q '"installedAt"' "$WS/.agentspace-version.json" || { bad "installedAt missing"; CONV_OK=0; }
  grep -q '"lastUpdatedAt": "'"$TODAY"'"' "$WS/.agentspace-version.json" || { bad "lastUpdatedAt != today"; CONV_OK=0; }
  grep -q '"version": "'"$NEW"'"' "$WS/.agentspace-architecture.json" || { bad "architecture.json != v$NEW"; CONV_OK=0; }
  diff -rq "$ASSETS/scripts" "$WS/scripts" >/dev/null 2>&1 && ok "scripts byte-identical to assets" || { bad "scripts differ from assets"; CONV_OK=0; }
  DR="$(bash "$WS/scripts/doctor.sh" 2>/dev/null | tail -1 || true)"
  if [ "$DR" = "Workspace consistent ✓" ]; then ok "doctor green"; else bad "doctor: $DR"; CONV_OK=0; fi
  # Capture the whole output before grepping: `bash ... | grep -q` closes the pipe
  # early and status.sh dies of SIGPIPE under pipefail (grep -q SIGPIPE).
  ST_OUT="$(bash "$WS/scripts/status.sh" "$NEW" 2>/dev/null || true)"
  if printf '%s' "$ST_OUT" | grep -qF "# AGENTSPACE Status"; then ok "status.sh renders"; else bad "status.sh failed to render"; CONV_OK=0; fi
  rec_conv="Convergence: $( [ "$CONV_OK" -eq 1 ] && echo PASS || echo FAIL ) (manifest-only commit, scripts byte-identical, doctor green, status renders)"

  # ---- record lines ----
  if [ "$N_VERBS" -gt 0 ]; then
    rec_verbs="Mechanical verbs: PASS ($N_VERBS mechanical verb line(s) executed in the sandbox)"
  else
    rec_verbs="Mechanical verbs: N/A (no mechanical verb line in this changelog)"
  fi
  if [ "$SYNC_MODE" = changelog ]; then
    rec_sync="AGENTS.md sync: PASS (update-assets.sh sync-agents-md with the baselines of the changelog's sync line:${BASE_NAMES})"
  elif [ "$SYNC_MODE" = expansion ]; then
    rec_sync="AGENTS.md sync: PASS (expansion sync — update-assets.sh sync-agents-md with versions/v$OLD_VER/agents-md-light.md; no sync line in this changelog)"
  else
    rec_sync="AGENTS.md sync: N/A (no sync line in this changelog)"
  fi
  if [ "$kind" = full ]; then
    RECORD+=("Workspace: full (v$OLD_VER, the old ref's own init)")
    RECORD+=("$rec_preflight")
    RECORD+=("$rec_8a")
    RECORD+=("$rec_verbs")
    RECORD+=("$rec_sync")
    if [ "$HAS_8B" = yes ]; then
      RECORD+=("8b: MANUAL — agent executed the hand-written AGENTS.md text op per the changelog and flipped this line to PASS")
    else
      RECORD+=("8b: N/A (no hand-written AGENTS.md text op)")
    fi
    RECORD+=("8c: PASS (version markers + architecture.json)")
    RECORD+=("$rec_verify")
    [ -n "$rec_canary" ] && RECORD+=("$rec_canary") || true
    RECORD+=("$rec_conv")
  else
    RECORD+=("Workspace: light (v$OLD_VER, the old ref's own light init) → full: $rec_preflight | expansion: $( [ ${#EXPANDED[@]} -gt 0 ] && echo "PASS ($N_EXP paths created)" || echo "FAIL (nothing created)") | $rec_8a | $rec_verbs | $rec_sync | 8c: PASS (version markers + architecture.json) | $rec_verify${rec_canary:+ | $rec_canary} | $rec_conv")
  fi
  return 0
}

run_path full
if [ "$HAS_LIGHT" = yes ] && [ "$HAS_8B" = no ]; then
  run_path light
elif [ "$HAS_8B" = yes ]; then
  echo
  echo "================ path: light → full ================"
  echo "  skipped (hand-written 8b op in this changelog: expand a light copy of the kept sandbox by hand when light workspaces are affected)"
  RECORD+=("Workspace: light → full: SKIPPED (hand-written 8b op — not mechanically reheasable)")
else
  echo
  echo "================ path: light → full ================"
  echo "  skipped (the old ref carries no light assets)"
fi

# --- record ------------------------------------------------------------------
RECORD_FILE="$VER_DIR/rehearsal.md"
if [ "$PASS" -eq 1 ]; then
  if [ "$HAS_8B" = yes ]; then
    RESULT_LINE="PENDING-8B — the agent runs 8b in the kept sandbox per the changelog and verifies it, then changes this line to PASS"
  else
    RESULT_LINE="PASS"
  fi
  {
    echo "# Changelog-driven update rehearsal — v$NEW"
    echo
    echo "Date: $TODAY"
    echo "Old ref: $OLD_REF"
    echo "Changelog: versions/v$NEW/CHANGELOG.md ($NBLOCKS change blocks, $N8A 8a-covered)"
    printf '%s\n' "${RECORD[@]+"${RECORD[@]}"}"
    echo "Result: $RESULT_LINE"
  } > "$RECORD_FILE"
  echo
  echo "== record written: ${RECORD_FILE#$ROOT/}"
  if [ "$HAS_8B" = yes ]; then
    KEEP=1
    echo "== rehearsal PASS (→ v$NEW); 8b pending agent execution:"
    echo "   sandbox kept at: $FULL_WS"
    echo "   execute the AGENTS.md text op per the changelog, then flip"
    echo "   'Result: PENDING-8B' to 'Result: PASS' in ${RECORD_FILE#$ROOT/}"
  else
    echo "== rehearsal PASS (→ v$NEW)"
  fi
  exit 0
else
  echo
  echo "== rehearsal FAILED — fix and re-run"
  exit 1
fi
