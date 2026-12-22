#!/usr/bin/env bash
# Benchmark v2 entry (dev-only): multi-track, multi-arm, git-bundle archives.
# Never auto-marks benchmark/state/benchmarked.json.
# Usage: bash benchmark/run-bench-v2.sh [--tasks ...] [--repeats 3] [--driver zcode|cmd]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export PYTHONDONTWRITEBYTECODE=1
exec python3 "$HERE/lib/v2/runner.py" "$@"
