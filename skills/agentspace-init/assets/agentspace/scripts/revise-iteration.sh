#!/usr/bin/env bash
# Thin wrapper: delegates to scripts/as.py verb "revise-iteration" (identical CLI and output).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
exec python3 "$SCRIPT_DIR/as.py" revise-iteration "$@"
