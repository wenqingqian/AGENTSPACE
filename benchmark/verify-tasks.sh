#!/usr/bin/env bash
# Verify every benchmark task package (baseline fails, reference passes).
# Usage: bash benchmark/verify-tasks.sh [--timeout 600]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$HERE/lib/verify-task.py" --all "$@"
