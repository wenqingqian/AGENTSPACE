#!/usr/bin/env bash
# Add the lifecycle fields a legacy note lacks: missing or empty `> Status:`
# becomes `unverified` (never auto-trusted as active), and `> Current:` is copied
# from the Conclusion section when absent. Lifecycle banners on non-active notes
# are refreshed. Existing non-empty values are never overwritten; --dry-run
# writes nothing. Rebuild notes.md afterwards with refresh-note-index.sh.
#
# Usage: notes-migrate.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: notes-migrate.sh [--dry-run]" ;;
esac

[ -d "$AS_ROOT/notes" ] || { echo "nothing"; exit 0; }
[ "$DRY" -eq 1 ] || as_lock

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
python3 - "$SCRIPT_DIR" "$AS_ROOT" "$DRY" <<'PY'
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import note_lib

changed, _ = note_lib.migrate_notes(sys.argv[2], dry=sys.argv[3] == "1")
if changed == 0:
    print("nothing")
PY
