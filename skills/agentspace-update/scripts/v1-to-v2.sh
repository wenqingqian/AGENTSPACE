#!/usr/bin/env bash
# Continue a v1.x AGENTSPACE ledger on the v2 workspace schema.
# Thin wrapper around v1_to_v2.py (plugin-managed; run via bash, not copied to WS).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$SCRIPT_DIR/v1_to_v2.py" "$@"
