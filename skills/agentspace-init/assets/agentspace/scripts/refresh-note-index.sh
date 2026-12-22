#!/usr/bin/env bash
# Rebuild notes.md from notes/*.md using the shared admission rule: only notes
# with effective status `active` (Status active + valid Last verified + non-stale
# Scope + no active Topic conflict or supersession cycle) appear in notes.md.
# Non-active notes keep their files and receive a status banner. --dry-run
# previews without writing. Idempotent: prints `nothing` when unchanged.
#
# Usage: refresh-note-index.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: refresh-note-index.sh [--dry-run]" ;;
esac

NOTES="$AS_ROOT/notes.md"
[ -f "$NOTES" ] || { echo "nothing"; exit 0; }
[ "$DRY" -eq 1 ] || as_lock

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
python3 - "$SCRIPT_DIR" "$AS_ROOT" "$DRY" <<'PY'
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import note_lib

changed, summary, changed_paths = note_lib.rebuild_index(sys.argv[2], dry=sys.argv[3] == "1")
if changed:
    prefix = ("DRY-RUN " if sys.argv[3] == "1" else "CHANGED ")
    for rel in changed_paths:
        print(prefix + rel)
    print("active rows: " + str(summary.get("active", 0)))
    if summary.get("hidden", 0):
        detail = ", ".join(f"{k}={v}" for k, v in sorted(summary.get("by_status", {}).items()))
        print("excluded from default index: " + detail)
else:
    print("nothing")
PY
