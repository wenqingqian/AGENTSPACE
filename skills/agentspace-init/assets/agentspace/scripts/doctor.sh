#!/usr/bin/env bash
# Consistency check: entry tables / full indexes ↔ filesystem.
# Issues reported; tier-1 repairs (latest symlink, orphan table rows, missing
# notes.md rows, dangling handoff index rows) applied with --fix only. Check
# [18] is report-only: organization hints ([hint] lines) never change the exit
# code and never block a wrap-up.
# Semantic issues are always reported, never auto-fixed.
# Usage: doctor.sh [--fix] [--data-links]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

FIX=0
DATA_LINKS=0
for a in "$@"; do
  case "$a" in
    --fix) FIX=1 ;;
    --data-links) DATA_LINKS=1 ;;
    *) printf 'error: unknown argument: %s\n' "$a" >&2; exit 2 ;;
  esac
done

issues=0
fixed=0
# Use printf to avoid echo interpreting leading `-`
# warn/ok only valid in main shell (pipe subshell changes don't propagate)
warn() { printf '  [issue] %s\n' "$*"; issues=$((issues + 1)); }
hint() { printf '  [hint] %s\n' "$*"; }
ok()   { printf '  [fixed] %s\n' "$*"; fixed=$((fixed + 1)); }

# Insert a row into notes.md after the first table separator line.
# notes.md has no "## " section heading, so as_insert_row cannot be used here.
notes_insert_row() {
  local row="$1" tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  # row travels via ENVIRON, not -v — awk -v would unescape the \| cells
  # produced by as_cell, corrupting the inserted notes row (audit R8)
  row="$row" awk '
    /^\|[ :|-]+\|$/ && !inserted { print; print ENVIRON["row"]; inserted=1; next }
    { print }
    END { if (!inserted) exit 3 }
  ' "$AS_ROOT/notes.md" > "$tmp" || { rm -f "$tmp"; warn "notes.md: table separator not found, row not inserted"; return 1; }
  as_atomic_write "$AS_ROOT/notes.md" "$tmp"
}

# Primary source ref (plan:NNNN / iteration_NNNN / exp_NNNN) of a note file, from its
# "> Source:" header line — first matching token wins, trailing context ignored.
# The numeric part is zero-pad-normalized (as_norm_id) so hand-written refs
# like plan:1 match the padded index rows / iteration dir names in [7]/[8].
note_primary_ref() {
  local ref
  ref="$(grep -E '^> Source:' "$1" 2>/dev/null | head -1 | grep -oE 'plan:[0-9]+|iteration_[0-9]+|exp_[0-9]+' | head -1 || true)"
  if [ -n "$ref" ]; then
    case "$ref" in
      plan:*)
        if [[ "${ref#plan:}" =~ ^[0-9]+$ ]]; then
          ref="plan:$(as_norm_id "${ref#plan:}")"
        fi ;;
      iteration_*)
        if [[ "${ref#iteration_}" =~ ^[0-9]+$ ]]; then
          ref="iteration_$(as_norm_id "${ref#iteration_}")"
        fi ;;
      exp_*)
        if [[ "${ref#exp_}" =~ ^[0-9]+$ ]]; then
          ref="exp_$(as_norm_id "${ref#exp_}")"
        fi ;;
    esac
  fi
  printf '%s' "$ref"
}

# --fix writes tables → take the same lock the write scripts use
if [ "$FIX" -eq 1 ]; then
  as_lock
fi

echo "== AGENTSPACE doctor: $AS_ROOT =="
# Snapshot identity (audit feedback): a report without the tree it describes
# cannot be compared across sessions — HEAD moved four commits during the audit
# that produced this check. Date + HEAD + a hash of the dirty set make two
# reports provably comparable.
if [ -e "$AS_ROOT/.git" ]; then
  snap_head="$(git -C "$AS_ROOT" rev-parse --short HEAD 2>/dev/null || true)"
  snap_status="$(git -C "$AS_ROOT" status --porcelain --untracked-files=all 2>/dev/null || true)"
  snap_dirty="$(printf '%s' "$snap_status" | grep -c . 2>/dev/null || true)"
  snap_hash="$(printf '%s' "$snap_status" | git -C "$AS_ROOT" hash-object --stdin 2>/dev/null | cut -c1-12 || true)"
  [ -n "$snap_dirty" ] || snap_dirty=0
  if [ "$snap_dirty" -eq 0 ]; then
    printf 'snapshot: HEAD %s · clean · %s\n' "${snap_head:-none}" "$(date '+%Y-%m-%d %H:%M:%S')"
  else
    printf 'snapshot: HEAD %s · dirty %s file(s) %s · %s\n' "${snap_head:-none}" "$snap_dirty" "${snap_hash:-?}" "$(date '+%Y-%m-%d %H:%M:%S')"
  fi
fi
echo

# ---- 0. git worktree: uncommitted changes (milestone commit may have been skipped) ----
# The workspace's OWN .git dir is required — rev-parse alone walks up and would
# report the HOST repo's dirty state when the workspace has no own repo. A
# missing .git therefore has two shapes: inside another repository git falls
# through to it (update/rollback silently target the wrong history — an issue),
# while a standalone ledger is merely missing a capability (a note).
# With parallel lanes active, dirty files may belong to a lane (its in-flight
# edits or merge window) rather than to the mainline session — the warning names
# the active lanes so the dirt gets attributed before a commit.
echo "[0] git worktree"
if [ -e "$AS_ROOT/.git" ]; then  # -e covers git worktrees (.git as file), matches init contract
  dirty="$(git -C "$AS_ROOT" status --porcelain --untracked-files=all 2>/dev/null | wc -l | tr -d ' ' || true)"
  if [ "${dirty:-0}" -ne 0 ]; then
    lanes=""
    [ -f "$AS_ROOT/.agentspace-parallel-workspace.txt" ] && \
      lanes="$(awk -F'|' '$1 == "PLAN" { s = s (s ? ", " : "") $2 ":" $3 } END { print s }' "$AS_ROOT/.agentspace-parallel-workspace.txt" 2>/dev/null || true)"
    if [ -n "$lanes" ]; then
      warn "uncommitted changes ($dirty file(s)); run a milestone commit — active parallel lanes ($lanes): attribute first, the dirty files may belong to a lane or a merge window (merge state belongs to the locking lane)"
    else
      warn "uncommitted changes ($dirty file(s)); run a milestone commit"
    fi
    # Owner grouping (audit feedback): one total tells nothing about what to
    # commit. Group by the object the path belongs to, largest first.
    owners="$(printf '%s\n' "$snap_status" | sed 's/^...//' | awk '
      function owner(p) {
        if (p ~ /^plan\/(todo|done)\/[0-9][0-9][0-9][0-9]/) { match(p, /[0-9][0-9][0-9][0-9]/); return "plan:" substr(p, RSTART, 4) }
        if (p ~ /^plan\//) return "plan"
        if (p ~ /^iterations\/iteration_[0-9]+/) { match(p, /iteration_[0-9]+/); return substr(p, RSTART, RLENGTH) }
        if (p ~ /^iterations\//) return "iterations"
        if (p ~ /^exp\//) return "exp"
        if (p ~ /^notes\//) return "notes"
        if (p ~ /^tests\//) return "tests"
        if (p ~ /^examples\//) return "examples"
        if (p ~ /^handoff\//) return "handoff"
        return "other"
      }
      { c[owner($0)]++ }
      END { for (k in c) printf "%d\t%s\n", c[k], k }
    ' | sort -rn | head -6 | awk -F'\t' '{printf "%s%s (%s)", (n++ ? ", " : ""), $2, $1} END { print "" }')"
    [ -n "$owners" ] && printf '  [hint] dirty owners: %s\n' "$owners"
  fi
else
  enclosing="$(git -C "$AS_ROOT" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -n "$enclosing" ]; then
    warn "ledger has no git repository of its own — git falls through to $enclosing; update and rollback are unsafe until the ledger repo is restored"
  else
    printf '  [note] ledger has no git repository of its own (update/rollback need one)\n'
  fi
fi

# ---- 1. latest symlink ----
# Report-only without --fix: doctor is invoked read-only from status.sh, and an
# unguarded write would make the "read-only workbench" mutate the workspace
# (audit F1). Repairs happen under --fix only, like every other tier-1 item.
echo "[1] iterations/latest"
L="$AS_ROOT/iterations/latest"
if [ -L "$L" ] && [ ! -e "$L" ]; then
  if [ "$FIX" -eq 1 ]; then
    rm -f "$L"
    ok "latest symlink broken, removed"
  else
    warn "latest symlink broken (run --fix to repair)"
  fi
fi
if [ ! -L "$L" ]; then
  last="$(ls -d "$AS_ROOT"/iterations/iteration_[0-9]* 2>/dev/null | sort | tail -1 || true)"
  if [ -n "$last" ]; then
    if [ "$FIX" -eq 1 ]; then
      ln -sfn "$(basename "$last")" "$L"
      ok "latest -> $(basename "$last")"
    else
      warn "iterations/latest missing (run --fix to repair)"
    fi
  fi
fi

# ---- 2. plan: files ↔ entry table ↔ full index ----
echo "[2] plan consistency"
shopt -s nullglob

for f in "$AS_ROOT"/plan/todo/[0-9]*.md; do
  id="$(basename "$f" | cut -d- -f1)"
  [ -n "$(as_row_cell "$AS_ROOT/plan.md" "$id" 3)" ] \
    || warn "plan.md Todo missing $id ($(basename "$f"))"
  grep -q "^| *$id *|" "$AS_ROOT/plan/index.md" \
    || warn "plan/index.md missing $id ($(basename "$f"))"
done

for f in "$AS_ROOT"/plan/done/[0-9]*.md; do
  id="$(basename "$f" | cut -d- -f1)"
  grep -q "^| *$id *|" "$AS_ROOT/plan/index.md" \
    || warn "plan/index.md missing completed $id ($(basename "$f"))"
done

# Todo rows must have corresponding files
todo_ids="$(awk -F'|' -v sec="$SEC_TODO" '
  $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { gsub(/ /, "", $2); print $2 }
' "$AS_ROOT/plan.md" 2>/dev/null || true)"
for id in $todo_ids; do
  # Normalize before matching files: a hand-written `| 1 |` row must resolve
  # to 0001-*.md — deleting on the raw id would remove a live row (audit R4)
  if [[ "$id" =~ ^[0-9]+$ ]]; then
    id="$(as_norm_id "$id")"
  else
    warn "plan.md Todo row $id malformed (non-numeric id) — not removed"
    continue
  fi
  # compgen -G: nullglob is on for the forward loops, which would turn a bare
  # unmatched glob into an empty arg and make `ls` succeed on cwd (silent no-op)
  if compgen -G "$AS_ROOT/plan/todo/$id-*.md" >/dev/null; then
    :
  elif [ "$FIX" -eq 1 ]; then
    before="$(wc -l < "$AS_ROOT/plan.md")"
    as_remove_row_section "$AS_ROOT/plan.md" "$SEC_TODO" "$id"
    if [ "$(wc -l < "$AS_ROOT/plan.md")" -lt "$before" ]; then
      ok "removed orphan Todo row $id (no file)"
    else
      # v0.3.3: a failed repair must not report green — surface it instead
      warn "plan.md orphan row $id NOT removed (section \"$SEC_TODO\" missing or drifted)"
    fi
  else
    warn "plan.md Todo row $id has no corresponding file (orphan row)"
  fi
done

# ---- 3. iterations: dirs ↔ entry table ↔ full index ----
echo "[3] iterations consistency"
for d in "$AS_ROOT"/iterations/iteration_[0-9]*; do
  [ -d "$d" ] || continue
  id="$(basename "$d" | sed 's/iteration_//')"
  [ -f "$d/readme.md" ] || warn "iteration_$id missing readme.md"
  grep -q "^| *$id *|" "$AS_ROOT/iterations/index.md" \
    || warn "iterations/index.md missing $id"
  # Only in-progress iterations must appear in entry table (completed may be truncated)
  if grep -q "^$STATUS_PROGRESS$" "$d/readme.md" 2>/dev/null; then
    grep -q "^| *$id *|" "$AS_ROOT/iterations.md" \
      || warn "iterations.md missing in-progress $id"
    # Resume-block freshness — wrap-up protocol step ①
    grep -Fq "$RESUME_PH_ITER" "$d/readme.md" \
      && warn "iteration_$id: Current state · next steps not updated (resume placeholder still present)"
    # F1 backstop (audit): v0.2.3-era readmes may carry duplicated sections —
    # a duplicated Result section with a leftover placeholder would block close.
    dup="$(grep -c '^## Result$' "$d/readme.md" 2>/dev/null || true)"
    [ "${dup:-0}" -le 1 ] || warn "iteration_$id: duplicated '## Result' section (${dup}x, v0.2.3-era template) — a leftover placeholder in the duplicate blocks closing; ask the user before cleaning"
  fi
done

# In-progress rows must have corresponding dirs
prog_ids="$(awk -F'|' -v sec="$SEC_PROGRESS" '
  $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
  /^## / { f=0 }
  f && /^\| [0-9]/ { gsub(/ /, "", $2); print $2 }
' "$AS_ROOT/iterations.md" 2>/dev/null || true)"
for id in $prog_ids; do
  # Normalize before matching dirs — same live-row protection as [2]
  if [[ "$id" =~ ^[0-9]+$ ]]; then
    id="$(as_norm_id "$id")"
  else
    warn "iterations.md in-progress row $id malformed (non-numeric id) — not removed"
    continue
  fi
  if [ -d "$AS_ROOT/iterations/iteration_$id" ]; then
    :
  elif [ "$FIX" -eq 1 ]; then
    before="$(wc -l < "$AS_ROOT/iterations.md")"
    as_remove_row_section "$AS_ROOT/iterations.md" "$SEC_PROGRESS" "$id"
    if [ "$(wc -l < "$AS_ROOT/iterations.md")" -lt "$before" ]; then
      ok "removed orphan in-progress row $id (no dir)"
    else
      # v0.3.3: a failed repair must not report green — surface it instead
      warn "iterations.md in-progress row $id NOT removed (section \"$SEC_PROGRESS\" missing or drifted)"
    fi
  else
    warn "iterations.md in-progress row $id has no corresponding dir (orphan row)"
  fi
done

# ---- 4. link validity: script-managed tables only (links are script contract output) ----
echo "[4] link validity"
# shellcheck disable=SC2016
for t in plan.md plan/index.md iterations.md iterations/index.md exp.md exp/index.md register.md; do
  tfile="$AS_ROOT/$t"
  [ -f "$tfile" ] || continue
  # Index files live in subdirectories: resolve their links relative to the
  # file that carries them (the renderer's rule), not the workspace root. Root
  # entry views keep root-relative resolution.
  tdir="$(dirname "$tfile")"
  tbase="$AS_ROOT"
  [ "$tdir" = "$AS_ROOT" ] || tbase="$tdir"
  # Only table data rows (| ...) — header pointers like the latest symlink are out of scope
  while IFS= read -r target; do
    [ -n "$target" ] || continue
    case "$target" in
      http://*|https://*|mailto:*|\#*) continue ;;
    esac
    # F5 (audit): strip #anchor suffixes — target must be a real file path.
    # A root-relative target in a subdirectory index resolves from the root but
    # renders broken from the index itself: legacy 1.8.0 rows are report-only
    # hints until fix-index-links.sh migrates them; a target that resolves from
    # neither place is a real broken link.
    target_path="${target%%#*}"
    if [ -e "$tbase/$target_path" ]; then
      :
    elif [ -e "$AS_ROOT/$target_path" ]; then
      hint "$t: link renders broken from the index directory (resolves from the workspace root) → $target (run fix-index-links.sh)"
    else
      warn "$t: broken link → $target"
    fi
  done < <(grep '^| ' "$tfile" | grep -o ']([^)]*)' | sed 's/^](//; s/)$//')
done

# Content documents (iteration readmes, plan prose, notes, exp manuals) are
# outside the script-managed table check above; a relative link that does not
# resolve from the document's own directory is report-only. plan/base/ is
# immutable and handoff/ is disposable, so both are skipped.
if [ -f "$AS_ROOT/scripts/doctor-content.py" ]; then
  while IFS= read -r _msg; do
    [ -n "$_msg" ] || continue
    hint "$_msg"
  done < <(python3 "$AS_ROOT/scripts/doctor-content.py" "$AS_ROOT" links 2>/dev/null || true)
fi

# ---- 5. contract: placeholder constants must still match templates ----
echo "[5] placeholder contract"
for pair in "RESUME_PH_ITER:templates/iteration-readme.md" "RESULT_PH_ITER:templates/iteration-readme.md" "RESULT_PH_PLAN:templates/plan.md" "RESULT_PH_EXP:templates/exp-manual.md"; do
  const="${pair%%:*}"; tpl="${pair##*:}"
  val="$(eval "printf '%s' \"\${$const}\"")"
  grep -Fq "$val" "$AS_ROOT/$tpl" || warn "constant $const no longer matches $tpl (contract drift — update the constant or the template)"
done

# ---- 6. cross-reference: iteration → plan ownership ----
echo "[6] iteration→plan ownership"
for d in "$AS_ROOT"/iterations/iteration_[0-9]*; do
  [ -d "$d" ] || continue
  id="$(basename "$d" | sed 's/iteration_//')"
  [ -f "$d/readme.md" ] || continue  # missing readme already reported by [3]
  # readme declares the parent plan: "> plan: NNNN"
  rd_plan="$(grep -E '^> plan: [0-9]+' "$d/readme.md" 2>/dev/null | head -1 | grep -o '[0-9][0-9]*' | head -1 || true)"
  if [ -z "$rd_plan" ]; then
    warn "iteration_$id: readme missing '> plan:' header (iteration must belong to a plan)"
    continue
  fi
  # zero-pad-normalize hand-written refs (plan:1 → 0001) before table/index lookups
  if [[ "$rd_plan" =~ ^[0-9]+$ ]]; then
    rd_plan="$(as_norm_id "$rd_plan")"
  fi
  # entry table row (In progress / Recently done) declares the plan: "| ID | plan:NNNN | ..."
  tb_plan="$(as_row_cell "$AS_ROOT/iterations.md" "$id" 3 | grep -o 'plan:[0-9][0-9]*' | cut -d: -f2 | head -1 || true)"
  if [ -n "$tb_plan" ] && [ "$tb_plan" != "$rd_plan" ]; then
    warn "iteration_$id: readme says plan:$rd_plan but iterations.md row says plan:$tb_plan (mismatch)"
  fi
  # parent plan must exist in the full index
  grep -q "^| *$rd_plan *|" "$AS_ROOT/plan/index.md" \
    || warn "iteration_$id: parent plan $rd_plan not found in plan/index.md"
done

# ---- 7. notes: files ↔ entry table + source contract ----
echo "[7] notes integrity"
for f in "$AS_ROOT"/notes/*.md; do
  [ -f "$f" ] || continue
  slug="$(basename "$f")"
  ref="$(note_primary_ref "$f")"
  if grep -qF "notes/$slug" "$AS_ROOT/notes.md"; then
    :
  elif [ "$FIX" -eq 1 ]; then
    topic="$(grep -E '^# ' "$f" | head -1 | sed 's/^# *//' || true)"
    date="$(grep -E '^> Created:' "$f" | head -1 | sed 's/^> Created:[[:space:]]*//' || true)"
    if notes_insert_row "| $(as_cell "$topic") |  |  | $ref | $(as_cell "$date") | [notes/$slug](notes/$slug) |"; then
      ok "notes.md: inserted row for $slug"
    fi
  else
    warn "notes.md missing a row for $slug (add a row with Source/Date/Link)"
  fi
  if [ -z "$ref" ]; then
    warn "notes/$slug: Source missing or malformed (need plan:NNNN / iteration_NNNN / exp_NNNN)"
  else
    case "$ref" in
      plan:*)
        pid="${ref#plan:}"
        grep -q "^| *$pid *|" "$AS_ROOT/plan/index.md" \
          || warn "notes/$slug: Source $ref not found in plan/index.md" ;;
      iteration_*)
        iid="${ref#iteration_}"
        [ -d "$AS_ROOT/iterations/iteration_$iid" ] \
          || warn "notes/$slug: Source $ref target dir not found" ;;
      exp_*)
        eid="${ref#exp_}"
        grep -q "^| *$eid *|" "$AS_ROOT/exp/index.md" \
          || warn "notes/$slug: Source $ref not found in exp/index.md" ;;
    esac
  fi
done
# entry rows must point at existing files (agent-maintained table → same link check as [4]);
# light workspaces (init-light, plan module only) have no notes.md — skip silently
if [ -f "$AS_ROOT/notes.md" ]; then
while IFS= read -r target; do
  [ -n "$target" ] || continue
  case "$target" in
    http://*|https://*|mailto:*|\#*) continue ;;
  esac
  [ -e "$AS_ROOT/${target%%#*}" ] || warn "notes.md broken link → $target"
done < <(grep '^| ' "$AS_ROOT/notes.md" | grep -o ']([^)]*)' | sed 's/^](//; s/)$//')
fi

# ---- 8. back-link discipline: iteration-sourced notes must link their readme ----
echo "[8] note back-links (iteration-sourced)"
for f in "$AS_ROOT"/notes/*.md; do
  [ -f "$f" ] || continue
  ref="$(note_primary_ref "$f")"
  case "$ref" in
    iteration_*)
      # v0.2.12 promised existing notes are NOT retrofitted — only notes
      # created on/after the discipline's adoption date must back-link
      created="$(grep -E '^> Created:' "$f" 2>/dev/null | head -1 | sed 's/^> Created:[[:space:]]*//' || true)"
      if [ -n "$created" ] && [ "$created" \< "2026-08-04" ]; then
        continue  # pre-discipline note — exempt
      fi
      # link-level check: a real markdown link target must point at the source
      # readme — exact "iteration_NNNN/readme.md" or a relative form ending in
      # "/iteration_NNNN/readme.md" (e.g. ../iterations/iteration_NNNN/readme.md).
      # Plain-text mentions are NOT a back-link; links to another iteration's
      # readme are NOT a back-link either.
      # Capture the match list instead of grep -q: an early-exit -q would SIGPIPE
      # the upstream grep under pipefail on large notes (false "no back-link").
      # || true absorbs the head-1 SIGPIPE case; no -q means grep never exits early.
      link="$(grep -o ']([^)]*)' "$f" | sed 's/^](//; s/)$//; s/#.*$//' \
               | grep -E "(^|/)$ref/readme\.md$" | head -1 || true)"
      [ -z "$link" ] && warn "notes/$(basename "$f"): Source $ref but no back-link to $ref/readme.md in Details (v0.2.12 discipline)" ;;
  esac
done

# ---- 9. version metadata: version marker ↔ architecture snapshot must agree ----
echo "[9] version metadata"
ver="$(grep -o '"version"[[:space:]]*:[[:space:]]*"[^"]*"' "$AS_ROOT/.agentspace-version.json" 2>/dev/null | head -1 | sed 's/.*: *"//; s/"$//' || true)"
arch="$(grep -o '"version"[[:space:]]*:[[:space:]]*"[^"]*"' "$AS_ROOT/.agentspace-architecture.json" 2>/dev/null | head -1 | sed 's/.*: *"//; s/"$//' || true)"
if [ -n "$ver" ] && [ -n "$arch" ] && [ "$ver" != "$arch" ]; then
  warn "version marker v$ver vs architecture snapshot v$arch (mismatch — run /agentspace-update, or fix once with user confirmation)"
fi

# ---- 10. handoff: index rows ↔ handoff files (residue) ----
# The index row and the handoff file are produced and consumed as a pair; a
# crash between the two leaves a dangling row or an orphan file, both
# gitignored (invisible to git, silent drift). --fix only removes dead index
# rows (the file is already gone — no data loss, same pattern as [2]/[3]);
# orphan files may still hold unread context, so they are reported with their
# path and left for the user to read and remove — doctor never deletes handoff
# files and never consumes (reading the snapshot first is the module contract).
echo "[10] handoff consistency"
HO_DIR="$AS_ROOT/handoff"
HO_INDEX="$HO_DIR/index.md"
rows=""
names=""
locs=""
indexed=""
if [ -d "$HO_DIR" ]; then
  if [ -f "$HO_INDEX" ]; then
    rows="$(awk -v sec="## $SEC_HANDOFF" '
      $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; next }
      /^## / { in_sec=0 }
      in_sec && /^\| / && !/^\| *name *\|/ && !/^\|[ :|-]+\|$/ { print }
    ' "$HO_INDEX" 2>/dev/null || true)"
  fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    # Fields located by shape (first name cell / last date cell), not by a bare
    # | split — descriptions may hold escaped \| (as_cell, v0.4.0 ENVIRON fix)
    tmp="${line#| }"; name="${tmp%% | *}"; rest="${tmp#* | }"
    date="${rest##* | }"; date="${date% |}"
    nodate="${rest% | *}"; loc="${nodate##* | }"; desc="${nodate%% | *}"
    if [ -z "$name" ] || [ -z "$loc" ] || [[ "$name" == *'|'* ]] || [[ "$loc" != handoff_*.md ]] || [[ "$loc" == */* ]] || [[ "$date" != [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] ]]; then
      warn "handoff index row malformed (expected \"| name | description | location | time |\"): $line"
      continue
    fi
    names+="$name"$'\n'; locs+="$loc"$'\n'
    indexed+="$loc"$'\t'"$name"$'\t'"$desc"$'\t'"$date"$'\n'
    if [ ! -e "$HO_DIR/$loc" ]; then
      if [ "$FIX" -eq 1 ]; then
        before="$(wc -l < "$HO_INDEX")"
        tmpf="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
        # Match on name AND the row's location cell: with duplicate names a
        # name-only first match could delete the LIVE row instead of the
        # dangling one. index() is literal (no regex metachars in loc).
        awk -F'|' -v sec="## $SEC_HANDOFF" -v name="$name" -v loc="$loc" '
          $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; print; next }
          /^## / { in_sec=0 }
          in_sec && /^\|/ && !done { c=$2; gsub(/^ +| +$/, "", c); if (c == name && index($0, loc)) { done=1; next } }
          { print }
        ' "$HO_INDEX" > "$tmpf" && as_atomic_write "$HO_INDEX" "$tmpf"
        if [ "$(wc -l < "$HO_INDEX")" -lt "$before" ]; then
          ok "removed dangling handoff row $name (file $loc missing)"
        else
          # v0.3.3 discipline: a failed repair must not report green
          warn "handoff row $name NOT removed (section \"$SEC_HANDOFF\" missing or drifted)"
        fi
      else
        warn "handoff index row $name → missing file $loc (dangling row — a crashed consume? --fix removes the row)"
      fi
    fi
  done <<< "$rows"
  # duplicate rows (hand-edit artifact; consume removes only the first match)
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    warn "duplicate handoff index rows: \"$d\" ($(printf '%s' "$names" | grep -Fxc -- "$d" || true)×) — keep one row, confirm with the user"
  done < <(printf '%s' "$names" | sort | uniq -d)
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    warn "duplicate handoff index locations: \"$d\" ($(printf '%s' "$locs" | grep -Fxc -- "$d" || true)×) — keep one row, confirm with the user"
  done < <(printf '%s' "$locs" | sort | uniq -d)
  # files without rows (orphans) — reported, never auto-deleted
  for f in "$HO_DIR"/handoff_*.md; do
    [ -e "$f" ] || continue
    loc="$(basename "$f")"
    if ! printf '%s\n' "$locs" | grep -Fx "$loc" >/dev/null; then
      warn "handoff file not indexed (orphan): $f — read it, then remove manually (doctor never deletes handoff files)"
      orphans+="$loc"$'\n'
    fi
  done
fi

# ---- 11. handoff staleness: unconsumed handoffs older than STALE_DAYS ----
# A handoff waits for the next session to consume it; one lingering past the
# threshold is likely abandoned, and being gitignored it would otherwise pile
# up invisibly. Report-only: consuming requires reading the snapshot first —
# doctor analyzes what the handoff is for and never deletes or consumes it.
echo "[11] handoff staleness"
if [ -d "$HO_DIR" ]; then
  # line-wise iteration — find output must not be word-split (a space anywhere
  # in the workspace path would fragment it) or glob-expanded.
  # find -mtime +N = strictly more than N whole days; +$((STALE_DAYS-1)) ⇒
  # STALE_DAYS days or more (default 7), so the check and the messages agree exactly.
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    loc="$(basename "$f")"
    # orphans were already reported by [10] — do not double-report
    if [ -n "${orphans:-}" ] && printf '%s\n' "$orphans" | grep -Fx "$loc" >/dev/null; then
      continue
    fi
    # --keep'd snapshots are intentionally preserved (marker written by
    # handoff.sh consume --keep) — not abandoned, so not stale
    if grep -Fq '> Status: kept (--keep,' "$f" 2>/dev/null; then
      continue
    fi
    info="$(printf '%s\n' "$indexed" | grep -F "$loc"$'\t' | head -1 || true)"
    name="?"; desc=""; date="?"
    if [ -n "$info" ]; then
      # tab-split preserving empty cells — IFS=$'\t' read would collapse an
      # empty description and shift the date into the description slot
      rest="${info#*$'\t'}"
      name="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
      desc="${rest%%$'\t'*}"; rest="${rest#*$'\t'}"
      date="$rest"
    fi
    # first non-empty, non-comment line under ## Next steps (comment blocks may be
    # multi-line — same state machine as status.sh)
    todo="$(awk '/^## Next steps[[:space:]]*$/ {in_todo=1; next}
                 in_todo && /^## / {exit}
                 in_todo && /^<!--/ { if ($0 !~ /-->/) inc=1; next }
                 inc && /-->/ { inc=0; next }
                 inc { next }
                 in_todo && /^[[:space:]]*$/ { next }
                 in_todo { print; exit }' "$f" 2>/dev/null || true)"
    [ -n "$todo" ] || todo="—"
    warn "stale handoff $name ($date, $loc): $desc — Next steps: $todo (consume it, or decide to keep/delete — doctor only reports)"
  done <<< "$(find "$HO_DIR" -maxdepth 1 -type f -name 'handoff_*.md' -mtime "+$((STALE_DAYS - 1))" 2>/dev/null || true)"
fi

# ---- 12. register: module rows ↔ module files ----
# register-module.sh contract: a registered module owns NAME.md or NAME/ in the
# workspace root — at least one of the two. A migration keeps a module whose
# directory outlived its entry file (or the reverse) and registers it with
# --adopt, which creates nothing; a module with neither half is a broken row.
# The section itself must exist exactly once: an update inserts rows into it.
# Report-only — re-creating a module requires user confirmation (register
# discipline), so doctor never auto-repairs here.
echo "[12] register consistency"
if [ -f "$AS_ROOT/register.md" ]; then
  REG_SEC="$(as_register_section "$AS_ROOT/register.md")"
  mods="$(awk -F'|' -v sec="## $REG_SEC" '
    $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; next }
    /^## / { in_sec=0 }
    in_sec && /^\| / && !/^\| *Module *\|/ && !/^\|[ :|-]+\|$/ {
      c=$2; gsub(/^ +| +$/, "", c); print c
    }
  ' "$AS_ROOT/register.md" 2>/dev/null || true)"
  while IFS= read -r m; do
    [ -n "$m" ] || continue
    if [[ ! "$m" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
      warn "register.md malformed module name: \"$m\" (expected lowercase alphanumeric/hyphen)"
      continue
    fi
    if [ ! -f "$AS_ROOT/$m.md" ] && [ ! -d "$AS_ROOT/$m/" ]; then
      warn "register.md: module $m has neither $m.md nor $m/ (register-module.sh contract: at least one of the two)"
    fi
  done <<< "$mods"
  n_sec="$(awk -v sec="## $REG_SEC" '$0 ~ ("^" sec "[[:space:]]*$") { n++ } END { print n + 0 }' "$AS_ROOT/register.md" 2>/dev/null || true)"
  if [ "${n_sec:-0}" -eq 0 ]; then
    warn "register.md: the \"## $REG_SEC\" section is missing — an update cannot register a module row into it (restore the heading from templates/register.md)"
  elif [ "${n_sec:-0}" -gt 1 ]; then
    warn "register.md: the \"## $REG_SEC\" section appears ${n_sec} times — an update would pick the first one"
  fi
  n_en="$(awk -v sec="## $SEC_REGISTERED" '$0 ~ ("^" sec "[[:space:]]*$") { n++ } END { print n + 0 }' "$AS_ROOT/register.md" 2>/dev/null || true)"
  n_legacy="$(awk -v sec="## $SEC_REGISTERED_LEGACY" '$0 ~ ("^" sec "[[:space:]]*$") { n++ } END { print n + 0 }' "$AS_ROOT/register.md" 2>/dev/null || true)"
  if [ "${n_en:-0}" -gt 0 ] && [ "${n_legacy:-0}" -gt 0 ]; then
    warn "register.md carries both \"## $SEC_REGISTERED\" and \"## $SEC_REGISTERED_LEGACY\" — keep one registry section"
  fi
fi

# ---- 13. standalone external-dependency discipline ----
# Active only in standalone mode (## agentspace mode block in AGENTS.md);
# hybrid mode: the whole mode concept is absent — check skipped.
# External refs (as_external_refs: symlinks resolving outside the workspace +
# absolute path tokens in registration source/link columns) are matched
# against the whitelist: hit → exempt; miss → violation, graded by size —
# large (≥ WHITELIST_LARGE_BYTES) refs have an auto-exempt path (--fix adds
# them; copying them is unrealistic), small refs --fix never touches
# (integration or explicit user exemption required). Whitelist hygiene:
# dead entries are reported, never deleted; small-file entries are flagged
# as user-confirmation-only.
echo "[13] standalone external refs"
if [ "$(as_mode)" = "standalone" ]; then
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    # A registered repo is a work target, not an external dependency — whitelist semantics are waived (v0.6.0)
    if cov="$(as_repo_covered "$ref")"; then
      printf '  [ok] inside registered repo %s (whitelist semantics waived): %s\n' "$cov" "$ref"
      continue
    fi
    if as_whitelisted "$ref"; then
      printf '  [ok] whitelisted: %s\n' "$ref"
      continue
    fi
    if [ -e "$ref" ]; then
      sz="$(as_ref_size_bytes "$ref")"
      if [ "${sz:-0}" -ge "$WHITELIST_LARGE_BYTES" ]; then
        warn "external large-file reference not whitelisted: $ref (>=1G — the auto-exempt path: doctor --fix or switching to standalone)"
        if [ "$FIX" -eq 1 ]; then
          add_whitelist_entry "$ref" >/dev/null
          ok "large-file reference auto-whitelisted: $ref"
        fi
      else
        warn "external reference not whitelisted: $ref (<1G — integrate it into AGENTSPACE/ or get an explicit user exemption; --fix does not handle it)"
      fi
    else
      warn "external reference target missing: $ref (broken reference)"
    fi
  done <<< "$(as_external_refs || true)"
  if [ -f "$AS_ROOT/.agentspace-whitelist" ]; then
    while IFS= read -r entry; do
      [ -n "$entry" ] || continue
      case "$entry" in \#*) continue ;; esac
      entry="$(as_whitelist_norm "$entry")"
      target="$entry"
      case "$entry" in
        /*) ;;
        *) target="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")/$entry" ;;
      esac
      if [ ! -e "$target" ]; then
        warn "whitelist entry is stale (target missing): $entry (external disk unmounted after a machine move? not auto-removed)"
      elif [ -d "$target" ] || [ -f "$target" ]; then
        sz="$(as_ref_size_bytes "$target")"
        if [ "${sz:-0}" -lt "$WHITELIST_LARGE_BYTES" ]; then
          # note only: an explicitly exempted small file is a legal state, doctor must not stay red —
          # the "explicit user confirmation" property is guaranteed by process discipline; doctor only reminds
          printf '  [note] small-file whitelist entry (needs explicit user confirmation): %s\n' "$entry"
        fi
      fi
    done < "$AS_ROOT/.agentspace-whitelist"
  fi
else
  echo "  (hybrid — check disabled)"
fi

# ---- 14. key code-repo registry consistency ----
# Rows valid (path exists, still a git repo, toplevel not drifted); nested
# form: the containing repo's shield (gitignore / info-exclude — behavioral
# check via git check-ignore) and no tracked workspace content (ls-files);
# hot unregistered repos under the project root (maxdepth 2 like init, the
# workspace's own repo excluded). A nested repo inside a REGISTERED repo is
# skipped only when the parent tracks it as a gitlink (a real submodule is
# the parent's affair); a standalone nested repo still gets the hot warning —
# that is exactly the "recently updated but unregistered" case. The hot scan arms only once
# the registry has at least one row: an empty registry means key-repo
# management was never opted into (init/update both ask, user may decline),
# and a red-forever nudge would only teach ignoring red — the soft hint for
# the empty case lives in status.sh's code-commit fallback line. All repairs
# here are tier-2 (user-confirmed): registry rows via repos.sh, shield writes
# touch a host file, so --fix never auto-repairs anything in [14].
echo "[14] key repo registry"
repos_snapshot="$(as_repos)"
while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  if [ ! -d "$repo" ]; then
    warn "registered repo path missing: $repo (moved/deleted? — after user confirmation, repos.sh --remove)"
    continue
  fi
  top="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "$top" ]; then
    warn "registered repo is no longer a git repository: $repo (.git missing — after confirmation, repos.sh --remove or restore)"
    continue
  fi
  topp="$(cd -P "$top" 2>/dev/null && pwd -P || true)"
  if [ -n "$topp" ] && [ "$topp" != "$repo" ]; then
    warn "registered repo toplevel drift: registered $repo, actual $topp (fix with --remove/--add after confirmation)"
  fi
  # nested form: this repo contains the workspace
  case "$AS_ROOT" in
    "$repo"/*)
      rel="${AS_ROOT#"$repo"/}"
      if ! git -C "$repo" check-ignore -q -- "$rel" 2>/dev/null; then
        warn "missing shield: $repo does not exempt $rel (either .gitignore or .git/info/exclude works — adding it needs user consent, doctor never edits host files)"
      fi
      leak="$(git -C "$repo" ls-files -- "$rel" 2>/dev/null | head -3 || true)"
      if [ -n "$leak" ]; then
        warn "workspace content is tracked by a registered repo: $repo → $rel (git ls-files hit, possibly a gitlink; the user decides how to clean it)"
      fi
      ;;
  esac
done <<< "$repos_snapshot"
# hot unregistered repos (project-root anchored; repos living outside the
# project tree are invisible to this scan — stated boundary). Armed only with
# a non-empty registry (see section header). `base` is computed once for BOTH
# this scan and the conventional-lane scan below (which runs regardless of
# registry state).
base="$(cd -P "$AS_ROOT/.." 2>/dev/null && pwd -P || echo "$AS_ROOT/..")"
if [ -n "$repos_snapshot" ]; then
while IFS= read -r gd; do
  [ -n "$gd" ] || continue
  rd="$(cd -P "$(dirname "$gd")" 2>/dev/null && pwd -P || true)"
  [ -n "$rd" ] || continue
  case "$rd" in
    "$AS_ROOT"|"$AS_ROOT"/*) continue ;;
  esac
  reg=0
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    if [ "$rd" = "$row" ]; then reg=1; break; fi
    case "$rd" in
      "$row"/*)
        # Nested inside a registered repo: exempt only when the parent tracks
        # it as a gitlink (real submodule); a standalone nested repo is the
        # unregistered case this scan exists for. No break — a later row may
        # still be the exact match.
        rel="${rd#"$row"/}"
        # capture-then-case, not grep -q on the pipeline: an early grep exit
        # would SIGPIPE-kill git (141) and the pipeline would fail under
        # pipefail — the gitlink exemption would be missed (false hot warning)
        m="$(git -C "$row" ls-files -s -- "$rel" 2>/dev/null || true)"
        case "$m" in
          160000*) reg=1; break ;;
        esac
        ;;
    esac
  done <<< "$repos_snapshot"
  [ "$reg" -eq 1 ] && continue
  hot="$(git -C "$rd" log -1 --since="$COMMIT_HOT_DAYS days ago" --format=%h 2>/dev/null || true)"
  [ -n "$hot" ] || continue
  warn "recently active but unregistered git repo: $rd (commits within $COMMIT_HOT_DAYS days — if it is a key code repo, repos.sh --add after user confirmation)"
done < <(find "$base" -maxdepth 2 -name .git 2>/dev/null || true)
else
  echo "  (registry empty — hot-repo scan disabled; init/update ask for registration, the soft hint is in status code commits)"
fi

# Conventional-lane scan (agentspace-parallel): every git checkout under the
# fixed worktree location <root>/worktrees/<plan-id>/<repo>/ MUST be registered
# — the commit gate fails closed there (exit 2) and an unregistered lane is
# either a discipline lapse or a stray directory, both worth surfacing. The
# generic hot scan above (maxdepth 2) cannot see these (depth 3). `_anchor-*`
# plan dirs are the §12 carve-out (pinned-SHA A/B anchors: no registration, no
# merge protocol). Armed unconditionally — the location only arises from
# deliberate skill use, and the report is accurate either way.
if [ -d "$base/worktrees" ]; then
  while IFS= read -r gd; do
    [ -n "$gd" ] || continue
    case "$(basename "$(dirname "$(dirname "$gd")")")" in
      _anchor-*) continue ;;
    esac
    rd="$(cd -P "$(dirname "$gd")" 2>/dev/null && pwd -P || true)"
    [ -n "$rd" ] || continue
    reg=0
    while IFS= read -r row; do
      [ -n "$row" ] || continue
      [ "$rd" = "$row" ] && { reg=1; break; }
    done <<< "$repos_snapshot"
    [ "$reg" -eq 1 ] && continue
    warn "fixed-location worktree not registered: $rd (a checkout under worktrees/<plan-id>/<repo>/ must be registered or the commit gate does not see it — repos.sh --add after user confirmation; anchor worktrees belong under _anchor-<name>/)"
  done < <(find "$base/worktrees" -mindepth 3 -maxdepth 3 -name .git 2>/dev/null || true)
fi

# ---- 15. commit discipline audit (registered repos, recent COMMIT_AUDIT_N) ----
# Ex-post net for whatever the pre-commit gate missed (manual commits, agent
# lapses). Same rule table as commit-check.sh — regexes/constants single-
# sourced in lib.sh; since v0.6.4 the content ban (added lines: code comments
# / string literals, via as_diff_added_hits) is audited too, first hit per
# category (message / content / blank-title) so no class is subsumed by another.
# REPORT-ONLY: rewriting history (rebase/filter-repo) is destructive and always
# the user's call; no tier touches it.
# Cost bound: per commit one git log (%B) + one git show (paths) + one git show
# (-U0 patch, content); the per-file cat-file size check runs only when the
# commit touches ≤ COMMIT_SIZE_CHECK_MAX paths, and the content scan truncates
# past COMMIT_AUDIT_LINE_MAX added lines — unbounded patch streams on huge
# commits would make every doctor run take minutes. Window fixed at
# COMMIT_AUDIT_N commits. Merge commits render as combined diffs — leaks are
# still detected but line numbers/excerpts are approximate; the report-only
# tier accepts this (a --first-parent switch would desync from the paths walk
# and is deliberately not taken).
echo "[15] commit discipline audit"
while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  [ -d "$repo" ] || continue  # stale rows already reported by [14]
  git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || continue
  # Parallel-flow audits (agentspace-parallel): armed per repo only on evidence
  # (plan-* branches in the shared namespace, or this path being a linked
  # worktree) — a repo on a conventional merge workflow must stay silent. The
  # merge-commit check fires only on the MAIN worktree's log: absorb merges on
  # lane branches are legal there by design.
  par=0; is_main_wt=1
  if as_parallel_evidence "$repo"; then
    par=1
    mwt="$(as_repo_main_worktree "$repo" 2>/dev/null || true)"
    [ -n "$mwt" ] && [ "$mwt" != "$repo" ] && is_main_wt=0
  fi
  while IFS= read -r sha; do
    [ -n "$sha" ] || continue
    msg="$(git -C "$repo" log -1 --format=%B "$sha" 2>/dev/null || true)"
    mhit="$(printf '%s' "$msg" | grep -inE "$COMMIT_BAN_PLAN_RE|$COMMIT_BAN_ITER_RE|$COMMIT_BAN_EXP_RE|$COMMIT_BAN_BASE_RE" 2>/dev/null | head -1 || true)"
    if [ -n "$mhit" ]; then
      warn "$repo @$sha: commit message carries a workspace bookkeeping reference — \"${mhit#*:}\" (already in history, report only: the user decides)"
    fi
    if [ "$par" -eq 1 ]; then
      dhit="$(printf '%s' "$msg" | grep -inE "$COMMIT_BAN_PLAN_DASH_RE" 2>/dev/null | head -1 || true)"
      if [ -n "$dhit" ]; then
        warn "$repo @$sha: commit message carries a dash-form lane id — \"${dhit#*:}\" (plan-NNNN is a branch name, not commit text; report only)"
      fi
      if [ "$is_main_wt" -eq 1 ]; then
        npar="$(git -C "$repo" rev-list --parents -n 1 "$sha" 2>/dev/null | awk '{print NF-1}')"
        if [ "${npar:-0}" -gt 1 ]; then
          warn "$repo @$sha: the mainline window holds a merge commit (${npar} parents) — squash discipline: one PR-named commit per accepted merge (agentspace-parallel §8.1; report only)"
        fi
      fi
    fi
    if as_msg_title_blank "$msg"; then
      warn "$repo @$sha: empty or blank commit title (already in history, report only: the user decides)"
    fi
    # content ban: added lines of the commit's own patch (same matcher as the
    # gate; deletions/binary/pure-rename never match). First hit per commit.
    if ! git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null; then
      printf '  [note] %s @%s: commit object unreadable — content scan skipped\n' "$repo" "$sha"
      chits=""
    else
    chits="$(git -C "$repo" -c diff.noprefix=false -c diff.mnemonicprefix=false show --no-ext-diff -M -U0 --diff-filter=ACMRT --format= "$sha" 2>/dev/null \
             | AS_LINE_MAX="$COMMIT_AUDIT_LINE_MAX" as_diff_added_hits 2>/dev/null || true)"
    chit="$(printf '%s\n' "$chits" | awk -F'\t' '$2 != "-more" && $2 != "-budget" { print; exit }' 2>/dev/null || true)"
    if [ -n "$chit" ]; then
      cpath="${chit%%$'\t'*}"; crest="${chit#*$'\t'}"
      clin="${crest%%$'\t'*}"; cex="${crest#*$'\t'}"
      warn "$repo @$sha: added commit content (code/comment) carries a bookkeeping reference — $cpath:$clin \"$cex\" (already in history, report only: the user decides)"
    fi
    printf '%s\n' "$chits" | grep -Fq $'\t-budget\t' && \
      printf '  [note] %s @%s: content scan hit the added-line budget — truncated\n' "$repo" "$sha"
    fi
    npaths=0; paths=""
    while IFS= read -r -d '' p; do
      [ -n "$p" ] || continue
      npaths=$((npaths + 1)); paths="$paths$p"$'\n'
      top="${p%%/*}"; pb="$(basename "$p")"
      case "$top" in
        AGENTSPACE) warn "$repo @$sha: commit touches a workspace path $p" ;;
      esac
      case "$pb" in
        events.out.tfevents.*) warn "$repo @$sha: commit carries an experiment-output signature $p (tensorboard event file)" ;;
      esac
      for d in $COMMIT_SIG_DIRS; do
        [ "$top" = "$d" ] && { warn "$repo @$sha: commit carries an experiment-output dir $d/ ($p)"; break; }
      done
    done < <(git -C "$repo" show -M --name-only -z --format= --diff-filter=ACMRT "$sha" 2>/dev/null || true)
    if [ "$npaths" -gt "$COMMIT_SIZE_CHECK_MAX" ]; then
      printf '  [note] %s @%s: commit touches %s paths (> %s) — the oversize-file check is skipped\n' "$repo" "$sha" "$npaths" "$COMMIT_SIZE_CHECK_MAX"
    else
      while IFS= read -r p; do
        [ -n "$p" ] || continue
        sz="$(git -C "$repo" cat-file -s "$sha:$p" 2>/dev/null || printf '0')"
        case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
        if [ "$sz" -ge "$COMMIT_BLOCK_BYTES" ]; then
          warn "$repo @$sha: commit carries an oversize file $p ($((sz / 1048576))MB >= $((COMMIT_BLOCK_BYTES / 1048576))MB)"
        fi
      done <<< "$paths"
    fi
  done < <(git -C "$repo" log -"$COMMIT_AUDIT_N" --format=%h 2>/dev/null || true)
done < <(as_repos)

# ---- 16. exp: manuals ↔ exp.md sections ↔ full index ↔ exp_spec ↔ exp_data ----
# Directionality notes:
# - exp_spec/ is TRACKED → bidirectional check (row↔dir both reported).
# - exp_data/ is gitignored local-only → a fresh clone lacks every exp_data dir,
#   so row→dir is a silent skip (never red on another machine); an exp_data dir
#   without an index row IS reported (script-created implies a row existed).
# - --fix is RECONCILIATION first: an exp.md Todo/Doing row whose manual sits in
#   the other open dir is MOVED to the matching section (a mid-script crash
#   between mv and table writes leaves exactly this shape); a row with no manual
#   anywhere is an orphan and is removed (same data-loss-free pattern as [2]/[3]).
echo "[16] exp consistency"
if [ -f "$AS_ROOT/exp/index.md" ] || [ -d "$AS_ROOT/exp" ]; then
  # forward: manual files → tables. Open manuals must appear in the entry view
  # IN THE MATCHING SECTION (section-bounded: a Recently done row does not count —
  # a completed row while the manual sits in todo/doing is an anomaly the rows
  # loop below reports from its side).
  for d in todo doing done; do
    for f in "$AS_ROOT"/exp/$d/exp_[0-9]*.md; do
      [ -f "$f" ] || continue
      id="$(basename "$f" | sed 's/^exp_//; s/-.*$//')"
      grep -q "^| *$id *|" "$AS_ROOT/exp/index.md" 2>/dev/null \
        || warn "exp/index.md missing exp_$id ($(basename "$f"))"
      if [ "$d" = "todo" ] || [ "$d" = "doing" ]; then
        if [ "$d" = "todo" ]; then want_sec="$SEC_TODO"; else want_sec="$SEC_EXP_DOING"; fi
        if ! awk -F'|' -v sec="$want_sec" -v id="$id" '
          $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
          /^## / { f=0 }
          f && /^\| [0-9]/ { c=$2; gsub(/^ +| +$/, "", c); if (c == id) { found=1; exit } }
          END { exit found ? 0 : 1 }
        ' "$AS_ROOT/exp.md" 2>/dev/null; then
          warn "exp.md $want_sec missing open exp_$id ($(basename "$f"))"
        fi
      fi
    done
  done
  # entry rows: section position ↔ dir position (reconcile under --fix, orphans removed)
  for pair_sec_dir in "$SEC_TODO:todo" "$SEC_EXP_DOING:doing"; do
    sec="${pair_sec_dir%%:*}"; want_dir="${pair_sec_dir##*:}"
    other_dir="doing"; [ "$want_dir" = "doing" ] && other_dir="todo"
    sec_ids="$(awk -F'|' -v sec="$sec" '
      $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
      /^## / { f=0 }
      f && /^\| [0-9]/ { gsub(/ /, "", $2); print $2 }
    ' "$AS_ROOT/exp.md" 2>/dev/null || true)"
    for id in $sec_ids; do
      if [[ "$id" =~ ^[0-9]+$ ]]; then
        id="$(as_norm_id "$id")"
      else
        warn "exp.md $sec row $id malformed (non-numeric id) — not removed"
        continue
      fi
      if compgen -G "$AS_ROOT/exp/$want_dir/exp_$id-*.md" >/dev/null; then
        continue
      fi
      if compgen -G "$AS_ROOT/exp/$other_dir/exp_$id-*.md" >/dev/null; then
        if [ "$FIX" -eq 1 ]; then
          title="$(as_row_cell "$AS_ROOT/exp.md" "$id" 3)"
          mdate="$(as_row_cell "$AS_ROOT/exp.md" "$id" 4)"
          mfile="$(compgen -G "$AS_ROOT/exp/$other_dir/exp_$id-*.md" | head -1)"
          dest="exp/$other_dir/$(basename "$mfile")"
          as_remove_row_section "$AS_ROOT/exp.md" "$sec" "$id"
          if [ "$other_dir" = "doing" ]; then tgt_sec="$SEC_EXP_DOING"; else tgt_sec="$SEC_TODO"; fi
          as_insert_row "$AS_ROOT/exp.md" "$tgt_sec" \
            "| $id | $title | $mdate | [$dest]($dest) |"
          ok "exp.md row exp_$id moved $sec → $tgt_sec (manual sits in exp/$other_dir/)"
        else
          warn "exp.md $sec row exp_$id: manual is in exp/$other_dir/ (section ≠ dir position — run --fix to reconcile)"
        fi
      elif [ "$FIX" -eq 1 ]; then
        before="$(wc -l < "$AS_ROOT/exp.md")"
        as_remove_row_section "$AS_ROOT/exp.md" "$sec" "$id"
        if [ "$(wc -l < "$AS_ROOT/exp.md")" -lt "$before" ]; then
          ok "removed orphan $sec row exp_$id (no manual)"
        else
          warn "exp.md orphan row exp_$id NOT removed (section \"$sec\" missing or drifted)"
        fi
      else
        warn "exp.md $sec row exp_$id has no corresponding manual (orphan row)"
      fi
    done
  done
  # index rows must own a manual somewhere
  idx_ids="$(grep -hoE '^\| *[0-9]+' "$AS_ROOT/exp/index.md" 2>/dev/null | grep -oE '[0-9]+' || true)"
  for id in $idx_ids; do
    compgen -G "$AS_ROOT/exp/todo/exp_$id-*.md" >/dev/null && continue
    compgen -G "$AS_ROOT/exp/doing/exp_$id-*.md" >/dev/null && continue
    compgen -G "$AS_ROOT/exp/done/exp_$id-*.md" >/dev/null && continue
    warn "exp/index.md row exp_$id has no manual in exp/todo|doing|done/"
  done
  # exp_spec (tracked): bidirectional
  if [ -d "$AS_ROOT/exp/exp_spec" ]; then
    for d in "$AS_ROOT"/exp/exp_spec/exp_[0-9]*; do
      [ -d "$d" ] || continue
      sid="$(basename "$d" | sed 's/^exp_//')"
      grep -q "^| *$sid *|" "$AS_ROOT/exp/index.md" 2>/dev/null \
        || warn "exp/exp_spec/exp_$sid has no exp/index.md row (orphan config dir)"
    done
  fi
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ -d "$AS_ROOT/exp/exp_spec/exp_$id" ] \
      || warn "exp_$id: missing exp/exp_spec/exp_$id/ (config contract — new-exp.sh creates it)"
  done <<< "$idx_ids"
  # exp_data (local-only): dir → row only
  if [ -d "$AS_ROOT/exp/exp_data" ]; then
    for d in "$AS_ROOT"/exp/exp_data/exp_[0-9]*; do
      [ -d "$d" ] || continue
      did="$(basename "$d" | sed 's/^exp_//')"
      grep -q "^| *$did *|" "$AS_ROOT/exp/index.md" 2>/dev/null \
        || warn "exp/exp_data/exp_$did has no exp/index.md row (orphan data dir)"
    done
  fi
  # hygiene: the exp_data ignore pattern must exist — a missing line lets the
  # next milestone commit sweep full experiment output into the
  # ledger's history (silent data-hygiene damage)
  grep -Fqx "exp/exp_data/" "$AS_ROOT/.gitignore" 2>/dev/null \
    || warn ".gitignore missing the exp/exp_data/ line (full experiment output would enter the ledger repo — see v1.3.0 CHANGELOG)"
fi

# ---- 17. base plans: files ↔ Base rows ↔ immutability ↔ derived-plan links ----
# Directionality notes:
# - plan/base/ files ↔ plan/index.md Base rows are checked bidirectionally, but
#   repair is asymmetric: an orphan ROW (no file) is removed under --fix (same
#   data-loss-free pattern as [2]/[3]); an orphan FILE is report-only — a row
#   cannot be rebuilt from the filename alone.
# - The entry view (plan.md Base section) mirrors only open states (pending review /
#   active); --fix reconciles it against the index both ways (view rows are
#   deterministically rebuildable from index cells).
# - Immutability is the load-bearing check: every row carrying a Checksum cell
#   (pinned by activate-base-plan.sh) must still hash to it. A mismatch is
#   report-only EVEN under --fix — a frozen anchor that changed is corruption
#   the user alone adjudicates, never something the scripts rewrite back.
# - Derived-plan links (regular rows' Base cell): a missing target is always
#   reported; a non-active target is reported only while the derived plan is
#   open (todo) — a replaced/voided anchor with open derived plans is exactly
#   the direction decision the user must make.
echo "[17] base plan consistency"
if [ -d "$AS_ROOT/plan/base" ] || grep -q '^| *base:' "$AS_ROOT/plan/index.md" 2>/dev/null; then
  _ESC="$(printf '\037')"
  base_ids="$(grep -hoE '^\| *base: *[0-9]+' "$AS_ROOT/plan/index.md" 2>/dev/null | grep -oE '[0-9]+' | sort -u || true)"
  # per-row state/hash reader (escape-aware; prints "state<TAB>hash")
  _base_state() {
    sed "s/\\\\|/$_ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v id="base:$1" -v esc="$_ESC" '
      BEGIN { pat="^\\| *" id " *\\|" }
      $0 ~ pat {
        s=$4; h=$7; gsub(/^ +| +$/, "", s); gsub(/^ +| +$/, "", h)
        gsub(esc, "\\|", s); gsub(esc, "\\|", h); print s "\t" h; exit
      }
    '
  }
  # forward: files → index row. (Entry-view presence for open states is
  # reported ONCE, with --fix repair, by the open-state reconciliation loop
  # below — checking it here too would double-warn the same defect.)
  for f in "$AS_ROOT"/plan/base/[0-9]*.md; do
    [ -f "$f" ] || continue
    id="$(basename "$f" | cut -d- -f1)"
    grep -q "^| *base:$id *|" "$AS_ROOT/plan/index.md" 2>/dev/null \
      || warn "plan/index.md Base section missing base:$id ($(basename "$f"))"
  done
  # reverse: index rows → file; retire-crash window; activation-crash window
  for id in $base_ids; do
    key="base:$id"
    st="$(_base_state "$id")"; state="${st%%$'\t'*}"; hash="${st##*$'\t'}"
    if ! compgen -G "$AS_ROOT/plan/base/$id-*.md" >/dev/null; then
      if [ "$FIX" -eq 1 ]; then
        before="$(wc -l < "$AS_ROOT/plan/index.md")"
        as_remove_row "$AS_ROOT/plan/index.md" "$key"
        if [ "$(wc -l < "$AS_ROOT/plan/index.md")" -lt "$before" ]; then
          ok "removed orphan Base row $key (no file)"
        else
          warn "plan/index.md orphan Base row $key NOT removed (row drifted)"
        fi
        as_remove_row "$AS_ROOT/plan.md" "$key" 2>/dev/null || true
      else
        warn "plan/index.md Base row $key has no file in plan/base/ (orphan row)"
      fi
      continue
    fi
    [ "$state" = "active" ] && [ -z "$hash" ] \
      && warn "$key is active but carries no activation checksum (activation crash window — discuss with the user, do not hand-edit)"
  done
  # entry view ↔ index open states (reconcile under --fix)
  view_keys="$(awk -F'|' -v sec="$SEC_BASE" '
    $0 ~ ("^## " sec "[[:space:]]*$") { f=1; next }
    /^## / { f=0 }
    f && /^\| base:/ { c=$2; gsub(/^ +| +$/, "", c); print c }
  ' "$AS_ROOT/plan.md" 2>/dev/null || true)"
  for key in $view_keys; do
    st="$(_base_state "${key#base:}")"; state="${st%%$'\t'*}"
    if [ -z "$state" ]; then
      if [ "$FIX" -eq 1 ]; then
        before="$(wc -l < "$AS_ROOT/plan.md")"
        as_remove_row "$AS_ROOT/plan.md" "$key"
        [ "$(wc -l < "$AS_ROOT/plan.md")" -lt "$before" ] \
          && ok "removed orphan plan.md Base row $key (no index row)" \
          || warn "plan.md orphan Base row $key NOT removed (section \"$SEC_BASE\" missing or drifted)"
      else
        warn "plan.md Base row $key has no plan/index.md Base row (orphan row)"
      fi
    elif [ "$state" != "pending review" ] && [ "$state" != "active" ]; then
      if [ "$FIX" -eq 1 ]; then
        before="$(wc -l < "$AS_ROOT/plan.md")"
        as_remove_row "$AS_ROOT/plan.md" "$key"
        [ "$(wc -l < "$AS_ROOT/plan.md")" -lt "$before" ] \
          && ok "removed retired $key from plan.md Base view (index says $state — retire crash window)" \
          || warn "plan.md Base row $key NOT removed (section \"$SEC_BASE\" missing or drifted)"
      else
        warn "plan.md Base row $key still listed while index says $state (retire crash window — run --fix)"
      fi
    fi
  done
  for id in $base_ids; do
    key="base:$id"
    st="$(_base_state "$id")"; state="${st%%$'\t'*}"
    [ "$state" = "pending review" ] || [ "$state" = "active" ] || continue
    awk -F'|' -v sec="## $SEC_BASE" -v id="$key" '
      $0 ~ ("^" sec "[[:space:]]*$") { f=1; next }
      /^## / { f=0 }
      f && /^\| base:/ { c=$2; gsub(/^ +| +$/, "", c); if (c == id) { found=1; exit } }
      END { exit found ? 0 : 1 }
    ' "$AS_ROOT/plan.md" 2>/dev/null && continue
    if [ "$FIX" -eq 1 ]; then
      title="$(as_row_cell "$AS_ROOT/plan/index.md" "$key" 3)"
      mdate="$(as_row_cell "$AS_ROOT/plan/index.md" "$key" 5)"
      mfile="$(compgen -G "$AS_ROOT/plan/base/$id-*.md" | head -1)"
      [ -n "$mfile" ] || continue
      dest="plan/base/$(basename "$mfile")"
      as_insert_row "$AS_ROOT/plan.md" "$SEC_BASE" \
        "| $key | $title | $state | $mdate | [$dest]($dest) |"
      ok "plan.md Base view re-added $key ($state)"
    else
      warn "plan.md Base section missing open $key (run --fix to re-add from the index)"
    fi
  done
  # immutability: rows carrying a Checksum cell must still hash to it (report-only
  # under --fix as well — a frozen anchor is never rewritten by the scripts)
  if command -v python3 >/dev/null 2>&1; then
    pin_rows="$(sed "s/\\\\|/$_ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v esc="$_ESC" '
      /^\| *base:/ {
        id=$2; h=$7; gsub(/^ +| +$/, "", id); gsub(/^ +| +$/, "", h)
        gsub(esc, "\\|", id); gsub(esc, "\\|", h)
        if (h != "") print id "\t" h
      }
    ')"
    while IFS=$'\t' read -r key hash; do
      [ -n "$key" ] && [ -n "$hash" ] || continue
      id="${key#base:}"
      f="$(compgen -G "$AS_ROOT/plan/base/$id-*.md" | head -1 || true)"
      [ -n "$f" ] || continue
      now="$(PYTHONIOENCODING=utf-8 python3 -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest()[:12])" "$f" 2>/dev/null || true)"
      [ "$now" = "$hash" ] || warn "$key no longer matches its activation checksum ($hash → ${now:-unreadable}) — a base plan is immutable once activated; do NOT rewrite or restore it yourself, the user decides"
    done <<< "$pin_rows"
  else
    printf '  [note] python3 not found — base plan checksum verification skipped\n'
  fi
  # derived-plan links: Base cells in regular index rows (escape-aware read)
  link_rows="$(sed "s/\\\\|/$_ESC/g" "$AS_ROOT/plan/index.md" 2>/dev/null | awk -F'|' -v esc="$_ESC" '
    /^\| [0-9]/ {
      gsub(/^ +| +$/, "", $2)
      b=$5; gsub(/^ +| +$/, "", b); gsub(esc, "\\|", b)
      if (b != "" && b != "-") { s=$4; gsub(/^ +| +$/, "", s); print $2 "\t" s "\t" b }
    }
  ')"
  while IFS=$'\t' read -r pid pstate cell; do
    [ -n "$pid" ] || continue
    IFS=',' read -r -a _toks <<< "$cell"
    for tok in "${_toks[@]}"; do
      tok="$(printf '%s' "$tok" | sed 's/^ *//; s/ *$//')"
      case "$tok" in
        base:*) ;;
        *) warn "plan:$pid Base cell token \"$tok\" malformed (expected base:NNNN)" ; continue ;;
      esac
      bid="${tok#base:}"
      grep -q "^| *base:$bid *|" "$AS_ROOT/plan/index.md" 2>/dev/null \
        || { warn "plan:$pid Base links $tok but no such Base row exists"; continue; }
      [ "$pstate" = "todo" ] || continue
      tstate="$(_base_state "$bid")"; tstate="${tstate%%$'\t'*}"
      [ "$tstate" = "active" ] || warn "plan:$pid derives from $tok which is \"$tstate\" — the anchor was retired/awaiting review while the plan is open; the user decides the direction (report-only)"
    done
  done <<< "$link_rows"
fi

# ---- 18. organization hints (report-only) ----
# The newer layout conventions are advisory by design: where a file sits never
# invalidates a workspace. [hint] lines are printed for the agent and the user
# to act on when convenient; they are not issues and never change the exit code.
echo "[18] organization hints"
for m in data utils; do
  [ -d "$AS_ROOT/$m" ] || continue
  n=0
  for f in "$AS_ROOT/$m"/*; do
    [ -f "$f" ] || continue
    case "$f" in *.gitkeep|*/README.md) continue ;; esac
    n=$((n + 1))
  done
  if [ "$n" -gt 0 ]; then
    hint "$m/ holds $n file(s) at the top level; group by topic under $m/<topic>/"
  fi
done
# A glob, not a find pipeline: [hint] output may never abort the check (an
# unreadable directory makes find exit non-zero and pipefail takes the whole
# script down before the summary). The glob also skips dotfiles, so a
# .gitkeep-only data/ stays quiet.
for d in "$AS_ROOT"/iterations/iteration_*/data; do
  [ -d "$d" ] || continue
  if [ -d "$d/runs" ]; then continue; fi
  n=0
  for f in "$d"/*; do
    [ -f "$f" ] || continue
    case "$f" in *.patch) continue ;; esac
    n=$((n + 1))
  done
  if [ "$n" -gt 0 ]; then
    hint "$(basename "$(dirname "$d")")/data/ holds $n loose file(s) and no runs/; one run one directory under data/runs/r<N>/ (see the readme Run log)"
  fi
done
# History corrections carry their evidence: a `corrected:` or `> correction:`
# line without an `(evidence: …)` / `证据：` suffix is report-only here (never
# an issue or a gate). Index and environment documents are checked too.
for f in "$AS_ROOT"/plan/done/*.md "$AS_ROOT"/plan/todo/*.md "$AS_ROOT"/iterations/iteration_*/readme.md "$AS_ROOT"/notes/*.md "$AS_ROOT/notes.md" "$AS_ROOT/env.md" "$AS_ROOT/tests.md" "$AS_ROOT/benchmarks.md" "$AS_ROOT"/exp/todo/*.md "$AS_ROOT"/exp/doing/*.md "$AS_ROOT"/exp/done/*.md; do
  [ -f "$f" ] || continue
  bad="$(awk '/(corrected:|correction:)/ && !/(evidence:|证据[:：])/ { print NR; exit }' "$f" 2>/dev/null || true)"
  if [ -n "$bad" ]; then
    hint "$(basename "$f"): a correction line carries no (evidence: …) — name the verifying source"
  fi
done
# Script-managed entry views must agree with the readme's H1 title: the entry
# Summary is written at creation and only revise-iteration.sh may correct it.
for d in "$AS_ROOT"/iterations/iteration_[0-9]*; do
  [ -d "$d" ] || continue
  id="$(basename "$d" | sed 's/iteration_//')"
  # index columns: ID|Plan|Summary|... — the leading empty awk field puts
  # Summary at 4 (v1.8.2: was 3, which compared the Plan cell with the H1).
  summary="$(as_row_cell "$AS_ROOT/iterations/index.md" "$id" 4 2>/dev/null || true)"
  h1="$(sed -n '1s/^# iteration_[0-9][0-9]*[[:space:]]*//p' "$d/readme.md" 2>/dev/null | sed 's/[[:space:]]*$//' || true)"
  [ -n "$summary" ] && [ -n "$h1" ] || continue
  if [ "$summary" != "$h1" ]; then
    hint "$(basename "$d"): readme H1 and index Summary differ — run revise-iteration.sh $id --summary \"…\" --evidence …"
  fi
done

# A half-migrated environment table and a stale host-root pointer are current-
# state problems the entry prose cannot show: report them, never edit them.
if [ -f "$AS_ROOT/tests.md" ]; then
  if grep -q '^## Experiment environment' "$AS_ROOT/tests.md"; then
    n_env="$(awk '/^## Experiment environment[[:space:]]*$/{f=1;next} f&&/^## /{exit} f&&/^\| /&&!/^\|[ :|-]+\|$/&&!/^\| *Item *\|/{n++} END{print n+0}' "$AS_ROOT/tests.md")"
    if [ "${n_env:-0}" -eq 0 ]; then
      hint "tests.md: the Experiment environment table is empty — env.md is the source of truth; delete the stale table or point to env.md"
    fi
  fi
fi
if [ -f "$AS_ROOT/../AGENTS.md" ] && grep -q 'AGENTSPACE/tests.md' "$AS_ROOT/../AGENTS.md"; then
  hint "host AGENTS.md still points to AGENTSPACE/tests.md; env.md is the source of truth (user-owned — report only)"
fi

echo "[19] data artifacts"
if [ -f "$AS_ROOT/scripts/doctor-content.py" ]; then
  while IFS= read -r _msg; do
    [ -n "$_msg" ] || continue
    hint "$_msg"
  done < <(python3 "$AS_ROOT/scripts/doctor-content.py" "$AS_ROOT" data 2>/dev/null || true)
fi

echo "[20] plan lifecycle"
for f in "$AS_ROOT"/plan/todo/*.md; do
  [ -f "$f" ] || continue
  checked="$(grep -c '^- \[x\]' "$f" 2>/dev/null || true)"
  unchecked="$(grep -c '^- \[ \]' "$f" 2>/dev/null || true)"
  if [ "${checked:-0}" -gt 0 ] && [ "${unchecked:-0}" -eq 0 ]; then
    id="$(basename "$f" | cut -d- -f1)"
    hint "plan:$id all milestones are checked but the plan is still todo — write Result and run complete-plan.sh $id done \"…\""
  fi
done

echo "[21] notes consistency"
if [ -f "$AS_ROOT/scripts/doctor-content.py" ] && [ -f "$AS_ROOT/notes.md" ]; then
  while IFS= read -r _msg; do
    [ -n "$_msg" ] || continue
    hint "$_msg"
  done < <(python3 "$AS_ROOT/scripts/doctor-content.py" "$AS_ROOT" notes 2>/dev/null || true)
fi

# [22] data symlinks (opt-in): gitignored data trees use symlinks to reuse
# checkpoint directories. Absolute targets break when the mount prefix changes
# (container /workspace vs host /nfs); relative targets resolve under both.
# They are runtime data, not external dependencies, so the default [13] scan
# prunes the data dirs and this check is report-only behind --data-links.
if [ "$DATA_LINKS" -eq 1 ]; then
  echo "[22] data symlinks"
  data_rows="$(as_data_links || true)"
  if [ -z "$data_rows" ]; then
    printf '  [ok] no absolute symlinks under exp/exp_data, data/ or iterations/*/data\n'
  else
    data_total="$(printf '%s\n' "$data_rows" | grep -c . 2>/dev/null || true)"
    [ -n "$data_total" ] || data_total=0
    printf '  [hint] %s absolute data symlink(s) — rewrite them as relative links (the same tree then works under every mount prefix)\n' "$data_total"
    printf '%s\n' "$data_rows" | awk -F'\t' -v root="$AS_ROOT/" '
      {
        p=$1; sub(root, "", p); n=split(p, a, "/")
        if (a[1] == "exp" && a[2] == "exp_data" && n >= 3) area="exp/exp_data/" a[3]
        else if (a[1] == "data") area="data"
        else if (a[1] == "iterations" && n >= 2) area="iterations/" a[2] "/data"
        else area="other"
        c[area]++
      }
      END { for (k in c) printf "%d\t%s\n", c[k], k }
    ' | sort -rn | head -10 | awk -F'\t' '{printf "  [hint] %s: %s link(s)\n", $2, $1}'
    printf '%s\n' "$data_rows" | head -3 | while IFS="$(printf '\t')" read -r link target; do
      printf '  [hint] sample: %s -> %s\n' "${link#"$AS_ROOT"/}" "$target"
    done
  fi
fi

echo
echo "== Done: $issues issues, $fixed auto-repaired =="
if [ "$issues" -eq 0 ]; then
  echo "Workspace consistent ✓"
else
  echo "Tip: do NOT hand-edit tables on your own. Discuss a repair plan with the user first;"
  echo "     a one-time manual fix explicitly confirmed by the user is the only allowed exception."
  exit 1
fi
