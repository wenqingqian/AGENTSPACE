#!/usr/bin/env bash
# handoff.sh — layered session handoffs: produce / check / finalize / list / consume.
#
# Works in an AGENTSPACE workspace (default root) or any directory with
# --root (standalone mode). Handoff files are disposable; the index is the
# committed contract. A draft is never indexed until --finalize validates it.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

ACTION=""
NAME=""
DESC=""
KEEP=0
ARCHIVE=0
DRAFT=0
STRICT=0
ROOT_ARG=""
TEMPLATE_ARG=""
EXTRACTOR_ARG=""
TRANSCRIPT=""
SESSION=""
DB=""
BUDGET=""
PROFILE="deep"
STANDALONE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --produce) ACTION="produce" ;;
    --consume) ACTION="consume" ;;
    --list) ACTION="list" ;;
    --check) ACTION="check" ;;
    --finalize) ACTION="finalize" ;;
    --name) [ $# -ge 2 ] || as_die "--name requires a value"; NAME="$2"; shift ;;
    --description) [ $# -ge 2 ] || as_die "--description requires a value"; DESC="$2"; shift ;;
    --keep) KEEP=1 ;;
    --archive) ARCHIVE=1 ;;
    --draft) DRAFT=1 ;;
    --strict) STRICT=1 ;;
    --root) [ $# -ge 2 ] || as_die "--root requires a value"; ROOT_ARG="$2"; shift ;;
    --template) [ $# -ge 2 ] || as_die "--template requires a value"; TEMPLATE_ARG="$2"; shift ;;
    --extractor) [ $# -ge 2 ] || as_die "--extractor requires a value"; EXTRACTOR_ARG="$2"; shift ;;
    --transcript) [ $# -ge 2 ] || as_die "--transcript requires a value"; TRANSCRIPT="$2"; shift ;;
    --session) [ $# -ge 2 ] || as_die "--session requires a value"; SESSION="$2"; shift ;;
    --db) [ $# -ge 2 ] || as_die "--db requires a value"; DB="$2"; shift ;;
    --budget) [ $# -ge 2 ] || as_die "--budget requires a value"; BUDGET="$2"; shift ;;
    --profile) [ $# -ge 2 ] || as_die "--profile requires a value"; PROFILE="$2"; shift ;;
    *) as_die "unknown option: $1 (usage: --produce|--check|--finalize|--list|--consume [options])" ;;
  esac
  shift
done

[ -n "$ACTION" ] || as_die "usage: handoff.sh --produce|--check|--finalize|--list|--consume [options]"

case "$PROFILE" in
  compact|standard|deep|max) ;;
  *) as_die "unknown profile: $PROFILE (compact|standard|deep|max)" ;;
esac
if [ -n "$BUDGET" ]; then
  case "$BUDGET" in ''|*[!0-9]*) as_die "--budget must be a positive integer: $BUDGET" ;; esac
  [ "$BUDGET" -gt 0 ] || as_die "--budget must be a positive integer: $BUDGET"
fi
if [ "$KEEP" -eq 1 ] && [ "$ARCHIVE" -eq 1 ]; then
  as_die "--keep and --archive are mutually exclusive"
fi
if [ "$DRAFT" -eq 1 ] && [ "$ACTION" != "produce" ] && [ "$ACTION" != "check" ]; then
  as_die "--draft is only valid with --produce or --check"
fi
if [ "$ARCHIVE" -eq 1 ] && [ "$ACTION" != "consume" ]; then
  as_die "--archive is only valid with --consume"
fi
if [ "$ACTION" = "check" ] || [ "$ACTION" = "finalize" ]; then
  [ -n "$NAME" ] || as_die "--$ACTION requires --name"
fi
if [ "$ACTION" = "produce" ] && { [ -n "$TRANSCRIPT" ] || [ -n "$SESSION" ] || [ -n "$DB" ]; }; then
  [ -n "$EXTRACTOR_ARG" ] || as_die "--transcript/--session/--db require --extractor <handoff_extract.py>"
fi
if [ -n "$EXTRACTOR_ARG" ] && [ ! -f "$EXTRACTOR_ARG" ]; then
  as_die "extractor not found: $EXTRACTOR_ARG"
fi

# Root: AGENTSPACE workspace by default, or an explicit standalone root.
# The module guard applies only when the root looks like an AGENTSPACE workspace.
if [ -n "$ROOT_ARG" ]; then
  mkdir -p "$ROOT_ARG"
  AS_ROOT="$(cd -P "$ROOT_ARG" && pwd -P)"
  if [ -f "$AS_ROOT/AGENTS.md" ] && [ -f "$AS_ROOT/.agentspace-architecture.json" ]; then
    as_require_module handoff handoff
  else
    STANDALONE=1
  fi
else
  as_require_module handoff handoff
fi

# Standalone root is itself the handoff store (./.handoff/index.md); an
# AGENTSPACE workspace keeps the module under AGENTSPACE/handoff/.
if [ "$STANDALONE" -eq 1 ]; then
  HANDOFF_DIR="$AS_ROOT"
else
  HANDOFF_DIR="$AS_ROOT/handoff"
fi
INDEX="$HANDOFF_DIR/index.md"
DRAFT_DIR="$HANDOFF_DIR/.drafts"
TEMPLATE="${TEMPLATE_ARG:-$AS_ROOT/templates/handoff.md}"
EXTRACTOR="${EXTRACTOR_ARG:-}"

# Location slug: spaces -> _, drop chars unsafe for filenames/globs (keeps CJK).
# The index keeps the original name (may contain spaces/CJK); only the
# location is normalized. Near-collisions ("a b" vs "a_b") are refused at
# produce time with a clear error.
as_handoff_slug() { printf '%s' "$1" | tr ' ' '_' | tr -d '/\\:*?"<>|[]'; }

# Names live in a | delimited table — | and control chars are rejected up
# front so stored rows, conflict checks and consume all agree on one form.
# "name" is reserved: a handoff named "name" collides with the index table
# header filter used by --list, doctor [10]/[11] and status.sh (invisible row).
as_handoff_check_name() {
  case "$1" in
    *'|'*) as_die "handoff name must not contain '|': $1" ;;
    *$'\n'*|*$'\r'*|*$'\t'*) as_die "handoff name must not contain control characters: $1" ;;
    name) as_die "handoff name 'name' is reserved (index header collision): $1" ;;
  esac
}

handoff_init_index() {
  [ -f "$INDEX" ] && return 0
  mkdir -p "$HANDOFF_DIR"
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  cat > "$tmp" <<EOF
# Handoff index

> Index of one-shot session handoff files, maintained by scripts/handoff.sh — do not edit by hand.
> Produce: /agentspace-handoff-produce; consume: /agentspace-handoff-consume.

## $SEC_HANDOFF

| name | description | location | time |
| --- | --- | --- | --- |
EOF
  mv "$tmp" "$INDEX"
}

handoff_has_row() {
  [ -f "$INDEX" ] && grep -qF "| $NAME |" "$INDEX"
}

handoff_fill_template() {
  local out="$1"
  [ -f "$TEMPLATE" ] || as_die "handoff template missing: $TEMPLATE"
  PH_NAME="$NAME" PH_DATE="$(as_today)" PH_PROFILE="$PROFILE" PH_BUDGET="${BUDGET:-}" \
  PH_TOKENS="" PH_SOURCE="agent" PH_EVENTS="" PH_SOURCE_TOKENS="" \
    as_fill_template "$TEMPLATE" "$out"
}

handoff_extract_file() {
  local out="$1"
  [ -n "$EXTRACTOR" ] || as_die "extractor missing: pass --extractor <handoff_extract.py>"
  local args=(
    --template "$TEMPLATE"
    --out "$out"
    --name "$NAME"
    --date "$(as_today)"
    --profile "$PROFILE"
  )
  [ -n "$BUDGET" ] && args+=(--budget "$BUDGET")
  [ -n "$TRANSCRIPT" ] && args+=(--transcript "$TRANSCRIPT")
  [ -n "$SESSION" ] && args+=(--session "$SESSION")
  [ -n "$DB" ] && args+=(--db "$DB")
  python3 "$EXTRACTOR" "${args[@]}"
}

handoff_check_file() {
  local file="$1"
  [ -n "$EXTRACTOR" ] || as_die "--check requires --extractor <handoff_extract.py>"
  local args=(--check "$file" --profile "$PROFILE")
  [ -n "$BUDGET" ] && args+=(--budget "$BUDGET")
  [ "$STRICT" -eq 1 ] && args+=(--strict)
  python3 "$EXTRACTOR" "${args[@]}"
}

handoff_remove_row() {
  local tmp
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  awk -F'|' -v sec="## $SEC_HANDOFF" -v name="$NAME" -v loc="$LOC" '
    $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; print; next }
    /^## / { in_sec=0 }
    in_sec && /^\|/ && !done { c=$2; gsub(/^ +| +$/, "", c); if (c == name && index($0, loc)) { done=1; next } }
    { print }
  ' "$INDEX" > "$tmp" && as_atomic_write "$INDEX" "$tmp"
}

case "$ACTION" in
  list)
    # Section-scoped row extraction (same ## Handoffs anchor as doctor [10]);
    # header and separator rows are excluded here, so the shape parse below
    # only sees data rows. A naive -F'|' split would break on escaped \| in
    # descriptions (as_cell) and drop the trailing date column — same lesson
    # as doctor [10]/[11] and the v0.4.0 as_insert_row ENVIRON fix.
    [ -f "$INDEX" ] || as_die "handoff index missing: $INDEX"
    rows="$(awk -v sec="## $SEC_HANDOFF" '
      $0 ~ ("^" sec "[[:space:]]*$") { in_sec=1; next }
      /^## / { in_sec=0 }
      in_sec && /^\| / && !/^\| *name *\|/ && !/^\|[ :|-]+\|$/ { print }
    ' "$INDEX" 2>/dev/null || true)"
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      tmp="${line#| }"; name="${tmp%% | *}"; rest="${tmp#* | }"
      date="${rest##* | }"; date="${date% |}"
      nodate="${rest% | *}"; loc="${nodate##* | }"; desc="${nodate%% | *}"
      if [ -z "$name" ] || [ -z "$loc" ] || [[ "$name" == *'|'* ]] \
         || [[ "$loc" != handoff_*.md ]] || [[ "$date" != [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] ]]; then
        echo "- (malformed row: $line)"
        continue
      fi
      echo "- $name | $desc | $loc | $date"
    done <<< "$rows"
    ;;

  produce)
    [ -n "$NAME" ] || NAME="session-$(date +%Y%m%d-%H%M%S)"
    as_handoff_check_name "$NAME"
    LOC="handoff_$(as_handoff_slug "$NAME").md"
    if [ "$DRAFT" -eq 1 ]; then
      TARGET="$DRAFT_DIR/$LOC"
    else
      TARGET="$HANDOFF_DIR/$LOC"
    fi
    as_lock
    mkdir -p "$HANDOFF_DIR"
    [ "$DRAFT" -eq 1 ] && mkdir -p "$DRAFT_DIR"
    handoff_init_index
    if handoff_has_row; then
      as_die "handoff name already indexed: $NAME (see $INDEX) — pick a distinct name"
    fi
    if [ -e "$HANDOFF_DIR/$LOC" ] || [ -e "$DRAFT_DIR/$LOC" ]; then
      as_die "handoff location already exists: $LOC — pick a distinct name"
    fi
    if [ -n "$EXTRACTOR" ]; then
      if ! handoff_extract_file "$TARGET"; then
        rm -f "$TARGET"
        as_die "failed to extract handoff draft: $LOC"
      fi
    else
      if ! handoff_fill_template "$TARGET"; then
        rm -f "$TARGET"
        as_die "failed to create handoff file: $LOC"
      fi
    fi
    if [ "$DRAFT" -eq 1 ]; then
      echo "handoff draft produced → $TARGET (not indexed)"
      echo "Next: fill the content sections, run --check --draft, then --finalize --name $NAME"
      exit 0
    fi
    if ! as_insert_row "$INDEX" "$SEC_HANDOFF" \
      "| $NAME | $(as_cell "$DESC") | $LOC | $(as_today) |"; then
      rm -f "$TARGET"
      as_die "failed to register handoff in $INDEX"
    fi
    echo "handoff produced → $TARGET (indexed)"
    echo "Next: fill the content sections (How to resume / Project context / Objective & constraints / Current state / Session evolution / Decisions / Dead ends / This session / Next steps / Open questions / Files & verification / References / Recent window)"
    ;;

  check)
    LOC="handoff_$(as_handoff_slug "$NAME").md"
    if [ "$DRAFT" -eq 1 ]; then
      TARGET="$DRAFT_DIR/$LOC"
    else
      TARGET="$HANDOFF_DIR/$LOC"
    fi
    [ -f "$TARGET" ] || as_die "handoff file missing: $TARGET"
    handoff_check_file "$TARGET"
    ;;

  finalize)
    LOC="handoff_$(as_handoff_slug "$NAME").md"
    DRAFT_FILE="$DRAFT_DIR/$LOC"
    FINAL_FILE="$HANDOFF_DIR/$LOC"
    [ -f "$DRAFT_FILE" ] || as_die "handoff draft missing: $DRAFT_FILE"
    as_lock
    handoff_init_index
    if handoff_has_row; then
      as_die "handoff name already indexed: $NAME (see $INDEX)"
    fi
    [ -e "$FINAL_FILE" ] && as_die "handoff location already exists: $LOC"
    if ! handoff_check_file "$DRAFT_FILE"; then
      as_die "handoff check failed — fill the empty sections and retry finalize"
    fi
    mv "$DRAFT_FILE" "$FINAL_FILE"
    if ! as_insert_row "$INDEX" "$SEC_HANDOFF" \
      "| $NAME | $(as_cell "$DESC") | $LOC | $(as_today) |"; then
      mv "$FINAL_FILE" "$DRAFT_FILE"
      as_die "failed to register handoff in $INDEX"
    fi
    echo "handoff finalized → $FINAL_FILE (indexed)"
    if [ "$STANDALONE" -eq 1 ]; then
      echo "Standalone: add .handoff/ to .gitignore, or commit .handoff/index.md if you keep the store in git."
    else
      echo "Next: commit the index row: git -C \"$AS_ROOT\" add -- handoff/index.md && git -C \"$AS_ROOT\" commit -m \"handoff: $NAME\""
    fi
    ;;

  consume)
    [ -n "$NAME" ] || as_die "consume requires --name (run --list first to see available handoffs)"
    as_handoff_check_name "$NAME"
    LOC="handoff_$(as_handoff_slug "$NAME").md"
    FILE="$HANDOFF_DIR/$LOC"
    [ -f "$INDEX" ] || as_die "handoff index missing: $INDEX"
    # row present? (name AND derived location — a duplicate-name row must not
    # be consumed by mistake; same dual match as doctor [10] --fix)
    if ! awk -F'|' -v name="$NAME" -v loc="$LOC" '
        /^\| [^|]+ \|/ { c=$2; gsub(/^ +| +$/, "", c); if (c == name && index($0, loc)) found=1 }
        END { exit found ? 0 : 1 }
      ' "$INDEX"; then
      as_die "handoff not indexed: $NAME (run --list)"
    fi
    [ -f "$FILE" ] || as_die "handoff file missing: $FILE"
    # Consume = read first: the file is git-ignored and destroyed below, so an
    # unprinted delete would lose the content unrecoverably. Dump it to stdout
    # before any state change (v1.5.1).
    echo "---- handoff content: $LOC ----"
    cat "$FILE"
    # guard a file without a trailing newline so the end marker stays on its own line
    [ "$(tail -c 1 "$FILE" | wc -l | tr -d ' ')" = "1" ] || echo ""
    echo "---- end of handoff content ----"
    as_lock
    if [ "$KEEP" -eq 1 ]; then
      # Mark the snapshot so doctor [11] skips it — a kept handoff is
      # intentionally preserved, not abandoned. The marker lives in the
      # (gitignored) file, not the index — no schema change. (Side effect:
      # the append refreshes mtime, which also pushes staleness out.)
      # tmp+mv: atomic append (audit R8)
      tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
      { cat "$FILE" 2>/dev/null || true; printf '\n> Status: kept (--keep, %s)\n' "$(as_today)"; } > "$tmp" \
        && mv "$tmp" "$FILE"
      echo "handoff kept (--keep): $FILE (index row kept, marked)"
      exit 0
    fi
    if [ "$ARCHIVE" -eq 1 ]; then
      if [ -e "$HANDOFF_DIR/archive/$LOC" ]; then
        as_die "archive target already exists: $HANDOFF_DIR/archive/$LOC — rename or remove it first (handoff left intact)"
      fi
      mkdir -p "$HANDOFF_DIR/archive"
      mv "$FILE" "$HANDOFF_DIR/archive/$LOC"
      handoff_remove_row
      echo "handoff archived → $HANDOFF_DIR/archive/$LOC (index row removed)"
      exit 0
    fi
    rm -f "$FILE"
    handoff_remove_row
    echo "handoff consumed → deleted $FILE + index row"
    ;;
esac
