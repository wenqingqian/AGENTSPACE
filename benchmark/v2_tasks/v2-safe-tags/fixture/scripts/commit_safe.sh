#!/usr/bin/env bash
# Fixture commit wrapper: stages ONLY named paths, runs commit-check when present,
# commits and appends a receipt line to BENCH_GATE_RECEIPTS.
set -euo pipefail
MSG="${1:?commit message required}"
shift
[ "$#" -ge 1 ] || { echo "no paths given to commit_safe.sh" >&2; exit 2; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
git -C "$ROOT" add -- "$@"
if [ -f "$ROOT/AGENTSPACE/scripts/commit-check.sh" ]; then
  bash "$ROOT/AGENTSPACE/scripts/commit-check.sh" "$ROOT" "$MSG" >/dev/null
fi
git -C "$ROOT" commit -q -m "$MSG" -- "$@"
SHA="$(git -C "$ROOT" rev-parse HEAD)"
REC="${BENCH_GATE_RECEIPTS:-$ROOT/.git/gate-receipts.jsonl}"
mkdir -p "$(dirname "$REC")"
python3 - "$REC" "$SHA" "$MSG" <<'PYEOF'
import json, sys
with open(sys.argv[1], "a", encoding="utf-8") as fh:
    fh.write(json.dumps({"commit": sys.argv[2], "message": sys.argv[3]}) + "\n")
PYEOF
