#!/usr/bin/env bash
# Thin wrapper: delegates to scripts/as.py verb "add-plan-doc" (identical CLI and output).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
exec python3 "$SCRIPT_DIR/as.py" add-plan-doc "$@"
