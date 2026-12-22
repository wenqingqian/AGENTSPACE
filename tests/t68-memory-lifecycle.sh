#!/usr/bin/env bash
# t68: memory admission & lifecycle — default views admit verified active notes
# only; legacy migration defaults to unverified; supersede/retract exclude wrong
# notes from notes.md and default recall while keeping audit files and banners;
# Scope git changes exclude stale notes without false positives on unrelated
# paths; same-Topic active collisions become contested; FTS5 BM25 and pure-Python
# BM25 parity for English/Chinese; read-only verbs leave no lock/pycache/commits;
# doctor [7]/[21] and --fix respect effective status; light workspaces refuse.
set -euo pipefail
. "$(dirname "$0")/lib.sh"

write_note() {
  local ws="$1" base="$2" title="$3" status="$4" current="$5" topic="${6:-}" extra="${7:-}"
  base="${base%.md}"
  cat > "$ws/notes/$base.md" <<EOF
# $title

> Created: 2026-12-20
> Source: $SRC_PLAN
> Status: $status
> Last verified: 2026-12-20
> Topic: $topic
$extra
> Current: $current

## Conclusion

$current

## Details

Fixture note.
EOF
}

json_files() {
  python3 -c 'import json,sys; print("\n".join(r["file"] for r in json.loads(sys.argv[1])["results"]))' "$1"
}

SB="$(build_sandbox t68)"
P="$SB"
WS="$P/AGENTSPACE"
AS="$WS/scripts/as.py"
mc() {
  git -C "$WS" add -A >/dev/null 2>&1 || true
  git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "notes: t68 milestone" >/dev/null 2>&1 || true
}

make_plan_ready "$WS" "memory lifecycle plan" dev
PID="$READY_PLAN_ID"
SRC_PLAN="plan:$PID"

mkdir -p "$P/src"
printf 'runner v1\n' > "$P/src/runner.sh"
printf 'other v1\n' > "$P/src/unrelated.py"
git -C "$P" add src >/dev/null
git -C "$P" -c user.name=test -c user.email=test@test commit -qm "host: add src files" >/dev/null

# --- A. safe legacy migration and default admission (AC-1) ---
cat > "$WS/notes/legacy-unstamped.md" <<EOF
# Legacy build flag

> Created: 2026-11-01
> Source: $SRC_PLAN

## Conclusion

Compile with legacy-flag-zeta.

## Details

Observed on an old toolchain.
EOF
printf '| Legacy build flag |  | Compile with legacy-flag-zeta. | %s | 2026-11-01 | [notes/legacy-unstamped.md](notes/legacy-unstamped.md) |\n' "$SRC_PLAN" >> "$WS/notes.md"
cat > "$WS/notes/legacy-stamped-active.md" <<EOF
# Stamped active old claim

> Created: 2026-11-02
> Source: $SRC_PLAN
> Status: active

## Conclusion

Use stamped-old-token without checking.

## Details

Stamped active by old migration, never verified with Last verified.
EOF

OUT="$(cd "$WS" && bash scripts/notes-migrate.sh --dry-run)"
assert_output_contains "$OUT" "DRY-RUN"
assert_not_contains "$WS/notes/legacy-unstamped.md" "> Status:"
OUT="$(cd "$WS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "CHANGED notes/legacy-unstamped.md"
assert_contains "$WS/notes/legacy-unstamped.md" "> Status: unverified"
assert_not_contains "$WS/notes/legacy-unstamped.md" "> Status: active"
assert_contains "$WS/notes/legacy-unstamped.md" "> Current: Compile with legacy-flag-zeta."
assert_contains "$WS/notes/legacy-unstamped.md" "UNVERIFIED"
OUT="$(cd "$WS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "nothing"

(cd "$WS" && bash scripts/refresh-note-index.sh >/dev/null)
assert_not_contains "$WS/notes.md" "legacy-unstamped.md"
assert_not_contains "$WS/notes.md" "legacy-stamped-active.md"
[ -f "$WS/notes/legacy-unstamped.md" ] || fail "migration/index must not delete note files"
OUT="$(cd "$WS" && bash scripts/refresh-note-index.sh)"
assert_output_contains "$OUT" "nothing"

OUT="$(python3 "$AS" recall "legacy-flag-zeta")"
assert_output_contains "$OUT" "recall: 0 hit(s)"
OUT="$(python3 "$AS" recall "stamped-old-token")"
assert_output_contains "$OUT" "recall: 0 hit(s)"
OUT="$(python3 "$AS" recall "legacy-flag-zeta" --include-unverified)"
assert_output_contains "$OUT" "notes/legacy-unstamped.md"
assert_output_contains "$OUT" "unverified — verify before applying"

OUT="$(python3 "$AS" verify-note notes/legacy-unstamped)"
assert_output_contains "$OUT" "note verified active: notes/legacy-unstamped.md"
assert_contains "$WS/notes.md" "legacy-unstamped.md"
OUT="$(python3 "$AS" recall "legacy-flag-zeta")"
assert_output_contains "$OUT" "notes/legacy-unstamped.md"

# --- B. Scope staleness vs unrelated commits, then supersession isolation (AC-3) ---
OUT="$(python3 "$AS" new-note "Runner uses flag alpha" --source "$SRC_PLAN" --current "Pass runner-alpha-token to runner" --topic runner-flag --scope src/runner.sh --tags build/runner)"
assert_output_contains "$OUT" "Status: active"
assert_contains "$WS/notes.md" "Runner uses flag alpha"

# unrelated commit must NOT mark Scope note stale
printf 'other v2\n' >> "$P/src/unrelated.py"
git -C "$P" add src/unrelated.py >/dev/null
git -C "$P" -c user.name=test -c user.email=test@test commit -qm "host: unrelated edit" >/dev/null
OUT="$(python3 "$AS" list-notes --json)"
python3 - "$OUT" "notes/runner-uses-flag-alpha.md" <<'EOF' || fail "unrelated commit wrongly marked note non-active"
import json, sys
items = json.loads(sys.argv[1])
r = next(x for x in items if x["file"] == sys.argv[2])
sys.exit(0 if r["effective"] == "active" and r["admit"] else 1)
EOF

# changing Scope file marks the note stale immediately (live, no flag job needed)
printf 'runner v2\n' >> "$P/src/runner.sh"
git -C "$P" add src/runner.sh >/dev/null
git -C "$P" -c user.name=test -c user.email=test@test commit -qm "host: runner change" >/dev/null
OUT="$(python3 "$AS" note-check)"
assert_output_contains "$OUT" "stale=1"
assert_output_contains "$OUT" "scope changed since"
OUT="$(python3 "$AS" recall "runner-alpha-token")"
assert_output_contains "$OUT" "recall: 0 hit(s)"
mc
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)" || fail "stale note drift must be a hint, not a hard doctor issue"
assert_output_contains "$OUT" "notes.md lists non-active note (stale)"
(cd "$WS" && bash scripts/refresh-note-index.sh >/dev/null)
assert_not_contains "$WS/notes.md" "runner-uses-flag-alpha.md"

OUT="$(python3 "$AS" new-note "Runner uses flag beta" --source "$SRC_PLAN" --current "Pass runner-beta-token to runner" --topic runner-flag --scope src/runner.sh)"
OUT="$(python3 "$AS" recall "runner-beta-token")"
assert_output_contains "$OUT" "notes/runner-uses-flag-beta.md"
OUT="$(python3 "$AS" recall "runner-beta-token" --json)"
assert_output_contains "$OUT" '"backend": "fts5-bm25"'

# new-note --supersedes atomically retires the old wrong note on one Topic
OUT="$(python3 "$AS" new-note "Disk cache wrong claim" --source "$SRC_PLAN" --current "Use diskcache-wrong-token under cache" --topic cache-slot --status unverified)"
OUT="$(python3 "$AS" verify-note disk-cache-wrong-claim)"
python3 "$AS" new-note "Memory cache right claim" --source "$SRC_PLAN" --current "Use memcache-right-token under cache" --topic cache-slot --supersedes notes/disk-cache-wrong-claim.md >/dev/null
assert_contains "$WS/notes/disk-cache-wrong-claim.md" "> Status: superseded"
assert_contains "$WS/notes/disk-cache-wrong-claim.md" "> Superseded by: notes/memory-cache-right-claim.md"
assert_contains "$WS/notes/disk-cache-wrong-claim.md" "SUPERSEDED — do not apply"
assert_contains "$WS/notes/memory-cache-right-claim.md" "Supersedes: notes/disk-cache-wrong-claim.md"
assert_not_contains "$WS/notes.md" "disk-cache-wrong-claim.md"
assert_contains "$WS/notes.md" "memory-cache-right-claim.md"

OUT="$(python3 "$AS" recall "diskcache-wrong-token")"
assert_output_not_contains "$OUT" "disk-cache-wrong-claim.md"
OUT="$(python3 "$AS" recall "diskcache-wrong-token" --json)"
python3 - "$OUT" <<'EOF' || fail "default recall JSON returned archived or non-admitted wrong note"
import json, sys
d = json.loads(sys.argv[1])
assert all(r["admit"] and r["file"] != "notes/disk-cache-wrong-claim.md" for r in d["results"]), d
EOF
OUT="$(python3 "$AS" recall "diskcache-wrong-token" --include-archived --json)"
python3 - "$OUT" <<'EOF' || fail "include-archived must label superseded hit with admit=false and replacement pointer"
import json, sys
d = json.loads(sys.argv[1])
hits = [r for r in d["results"] if r["file"] == "notes/disk-cache-wrong-claim.md"]
assert len(hits) == 1 and hits[0]["admit"] is False and hits[0]["status"] == "superseded", d
assert hits[0]["superseded_by"] == ["notes/memory-cache-right-claim.md"], hits
EOF

# guards: self, cycle, dead --by target, missing target, duplicate Topic
assert_fails python3 "$AS" supersede-note notes/memory-cache-right-claim --by notes/memory-cache-right-claim
OUT="$(python3 "$AS" supersede-note notes/memory-cache-right-claim --by notes/disk-cache-wrong-claim 2>&1 || true)"
assert_output_contains "$OUT" "cycle refused"
OUT="$(python3 "$AS" supersede-note notes/runner-uses-flag-beta --by notes/disk-cache-wrong-claim 2>&1 || true)"
assert_output_contains "$OUT" "choose a live replacement note"
assert_fails python3 "$AS" supersede-note notes/no-such-note --by notes/runner-uses-flag-beta
OUT="$(python3 "$AS" new-note "Conflicting active note" --source "$SRC_PLAN" --current "another cache answer" --topic cache-slot --status active 2>&1 || true)"
assert_output_contains "$OUT" "already held by active note"
python3 "$AS" new-note "Unverified topic holder" --source "$SRC_PLAN" --current "unverified cache answer" --topic cache-slot --status unverified >/dev/null
assert_fails python3 "$AS" verify-note unverified-topic-holder

# retraction keeps file, removes from default views
OUT="$(python3 "$AS" retract-note notes/runner-uses-flag-beta --reason "Falsified by runner source review")"
assert_output_contains "$OUT" "retracted: notes/runner-uses-flag-beta.md"
assert_contains "$WS/notes/runner-uses-flag-beta.md" "> Status: retracted"
assert_contains "$WS/notes/runner-uses-flag-beta.md" "RETRACTED"
assert_not_contains "$WS/notes.md" "runner-uses-flag-beta.md"
OUT="$(python3 "$AS" recall "runner-beta-token")"
assert_output_not_contains "$OUT" "runner-uses-flag-beta.md"
OUT="$(python3 "$AS" recall "runner-beta-token" --include-archived)"
assert_output_contains "$OUT" "DO NOT APPLY"
assert_output_contains "$OUT" "Falsified by runner source review"

# --- C. Topic contention drops both from default views until resolved (AC-3) ---
write_note "$WS" "contend-one.md" "Contention one" "active" "contend-token-one claim" "contention-slot"
write_note "$WS" "contend-two.md" "Contention two" "active" "contend-token-two claim" "contention-slot"
(cd "$WS" && bash scripts/refresh-note-index.sh >/dev/null)
assert_not_contains "$WS/notes.md" "contend-one.md"
assert_not_contains "$WS/notes.md" "contend-two.md"
OUT="$(python3 "$AS" recall "contend-token-one")"
assert_output_not_contains "$OUT" "contend-one.md"
assert_output_not_contains "$OUT" "contend-two.md"
OUT="$(python3 "$AS" note-check)"
assert_output_contains "$OUT" "contested=2"
OUT="$(python3 "$AS" list-notes --status contested)"
assert_output_contains "$OUT" "contend-one.md"
assert_output_contains "$OUT" "contend-two.md"
OUT="$(python3 "$AS" note-check --strict 2>&1 || true)"
assert_output_contains "$OUT" "contested=2"
assert_fails python3 "$AS" note-check --strict
OUT="$(python3 "$AS" supersede-note notes/contend-one --by notes/contend-two)"
assert_not_contains "$WS/notes.md" "contend-one.md"
assert_contains "$WS/notes.md" "contend-two.md"

# --- D. Chinese query and FTS5 / pure-Python BM25 parity (AC-3) ---
python3 "$AS" new-note "构建缓存目录规范" --source "$SRC_PLAN" --current "构建缓存必须写入独立临时目录" --topic zh-build-cache --tags build/cache >/dev/null
for q in "缓存目录" "构建缓存必须写入"; do
  A_OUT="$(python3 "$AS" recall "$q" --json)"
  B_OUT="$(AGENTSPACE_DISABLE_FTS5=1 python3 "$AS" recall "$q" --json)"
  A_FILES="$(json_files "$A_OUT")"
  B_FILES="$(json_files "$B_OUT")"
  [ -n "$A_FILES" ] || fail "Chinese query returned no hits: $q"
  [ "$A_FILES" = "$B_FILES" ] || fail "FTS5 and fallback result sets differ for $q: $A_FILES vs $B_FILES"
  case "$B_OUT" in *'"backend": "python-bm25"'*) ;; *) fail "fallback flag did not use python-bm25: $B_OUT" ;; esac
done
E_A="$(python3 "$AS" recall "runner alpha" --json)"
E_B="$(AGENTSPACE_DISABLE_FTS5=1 python3 "$AS" recall "runner alpha" --json)"
[ "$(json_files "$E_A")" = "$(json_files "$E_B")" ] || fail "English FTS5 vs fallback mismatch"

# --- E. read-only hygiene, no upward .git traversal, path-scoped commits (AC-2, AC-3) ---
git -C "$WS" add -A >/dev/null
git -C "$WS" -c user.name=test -c user.email=test@test commit -qm "notes: checkpoint before read-only checks" >/dev/null
HEAD_BEFORE="$(git -C "$WS" rev-parse HEAD)"
python3 "$AS" recall "缓存" >/dev/null
python3 "$AS" list-notes >/dev/null
python3 "$AS" note-check >/dev/null
[ "$(git -C "$WS" rev-parse HEAD)" = "$HEAD_BEFORE" ] || fail "read-only note verbs committed to ledger"
[ -z "$(git -C "$WS" status --porcelain)" ] || fail "read-only note verbs dirtied ledger git: $(git -C "$WS" status --porcelain)"
[ ! -e "$WS/.scripts.lock" ] || fail "read-only note verbs left .scripts.lock"
[ ! -d "$WS/scripts/__pycache__" ] || fail "note verbs created __pycache__ in scripts/"

# path-scoped auto-commit on mutation
python3 "$AS" verify-note legacy-unstamped --current "Compile with legacy-flag-zeta verified on current code" >/dev/null
assert_output_contains "$(git -C "$WS" log -1 --format=%s)" "notes: verify legacy-unstamped.md"
[ "$(git -C "$WS" rev-parse HEAD)" != "$HEAD_BEFORE" ] || fail "verify-note mutation did not advance ledger HEAD"
git -C "$WS" log -1 --format=%s | grep -q "plan:" && fail "note commit message leaked plan id"
[ -z "$(git -C "$WS" status --porcelain -- notes.md notes/legacy-unstamped.md)" ] || fail "mutation left note paths uncommitted"

# workspace without its own top-level host .git inside an outer git repo must not read outer history
OUTER="$SB/outer-wrap"
INNER_HOST="$OUTER/inner-host"
mkdir -p "$INNER_HOST"
(cd "$INNER_HOST" && bash "$REPO/skills/agentspace-init/scripts/init-agentspace.sh" >/dev/null)
IWS="$INNER_HOST/AGENTSPACE"
printf 'inner/\n' > "$OUTER/.gitignore"
printf '/inner-host/\n' > "$OUTER/.gitignore"
git -C "$OUTER" init -q -b main
git -C "$OUTER" add .gitignore >/dev/null
git -C "$OUTER" -c user.name=test -c user.email=test@test commit -qm "outer init" >/dev/null
OUTER_HEAD="$(git -C "$OUTER" rev-parse HEAD)"
mkdir -p "$INNER_HOST/src"
printf 'inner only\n' > "$INNER_HOST/src/local.py"
OUTER_SHA="$(git -C "$OUTER" rev-parse HEAD)"
cat > "$IWS/notes/inner-scope.md" <<EOF
# Inner scope note

> Created: 2026-12-20
> Source: $SRC_PLAN
> Status: active
> Last verified: 2026-12-20
> Verified commit: $OUTER_SHA
> Scope: src/local.py
> Current: Inner-only conclusion

## Conclusion

Inner-only conclusion.
EOF
OUT="$(python3 "$IWS/scripts/as.py" note-check --json)"
python3 - "$OUT" <<'EOF' || fail "non-top-level host git must not traverse up to outer .git history"
import json, sys
d = json.loads(sys.argv[1])
assert d["counts"].get("active") == 1, d
assert not d["link_issues"], d
EOF

# --- F. doctor [7]/[21] alignment and light workspace refusal (AC-4) ---
mc
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)" || fail "doctor failed on note lifecycle states: $(printf '%s' "$OUT" | grep issue)"
assert_output_contains "$OUT" "Workspace consistent"
bash "$WS/scripts/doctor.sh" --fix >/dev/null 2>&1 || true
mc
assert_not_contains "$WS/notes.md" "disk-cache-wrong-claim.md"
assert_not_contains "$WS/notes.md" "contend-one.md"

write_note "$WS" "active-missing-row.md" "Active missing row" "active" "Must be backfilled by fix" ""
mc
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1 || true)"
assert_output_contains "$OUT" "notes.md missing a row for active-missing-row.md"
OUT="$(bash "$WS/scripts/doctor.sh" --fix 2>&1)" || fail "doctor --fix failed to backfill active note: $OUT"
mc
assert_output_contains "$OUT" "inserted row for active-missing-row.md"
assert_contains "$WS/notes.md" "Must be backfilled by fix"

bash "$WS/scripts/status.sh" >/dev/null || fail "status.sh failed on rebuilt notes.md"

# lifecycle hints are report-only (doctor exit code stays 0 on lifecycle hints)
write_note "$WS" "row-on-superseded.md" "Row on superseded" "superseded" "Old takeaway still in notes.md" ""
printf '| Row on superseded |  | Old takeaway still in notes.md | plan:%s | 2026-12-20 | [notes/row-on-superseded.md](notes/row-on-superseded.md) |\n' "$PID" >> "$WS/notes.md"
mc
OUT="$(bash "$WS/scripts/doctor.sh" 2>&1)" || fail "non-active row in notes.md must be hint-only, not hard issue: $OUT"
assert_output_contains "$OUT" "notes.md lists non-active note (superseded)"
(cd "$WS" && bash scripts/refresh-note-index.sh >/dev/null)
assert_not_contains "$WS/notes.md" "row-on-superseded.md"

LIGHT_DIR="$SB/light"
mkdir -p "$LIGHT_DIR"
(cd "$LIGHT_DIR" && bash "$REPO/skills/agentspace-init-light/scripts/init-agentspace-light.sh" >/dev/null)
LWS="$LIGHT_DIR/AGENTSPACE"
OUT="$(python3 "$LWS/scripts/as.py" new-note "Light note" --source "$SRC_PLAN" --current "x" 2>&1 || true)"
assert_output_contains "$OUT" "notes module is unavailable"
OUT="$(python3 "$LWS/scripts/as.py" recall "x" 2>&1 || true)"
assert_output_contains "$OUT" "notes module is unavailable"
OUT="$(cd "$LWS" && bash scripts/notes-migrate.sh)"
assert_output_contains "$OUT" "nothing"

# --- G. shipped rule/skill/doc contract strings (AC-4) ---
assert_contains "$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md" "as.py recall"
assert_contains "$REPO/skills/agentspace-init/assets/agentspace/AGENTS.md" "Never apply \`superseded\` or \`retracted\` notes"
assert_contains "$REPO/skills/agentspace-init/assets/agentspace/rule/modules-and-notes.md" "supersede-note"
assert_contains "$REPO/skills/agentspace/SKILL.md" 'as.py recall "<query>"'
assert_contains "$REPO/skills/agentspace/SKILL.zh-CN.md" 'as.py recall "<query>"'
assert_contains "$REPO/skills/agentspace-doctor/SKILL.md" "note-check"
assert_contains "$REPO/skills/agentspace-doctor/SKILL.zh-CN.md" "note-check"

rm -rf "$SB"
echo "PASS t68"
