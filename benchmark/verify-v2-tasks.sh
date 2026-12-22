#!/usr/bin/env bash
# Offline verifier for Benchmark v2 tasks (no model calls).
# Usage: bash benchmark/verify-v2-tasks.sh [--tasks a,b] [--task-root DIR] [--keep-tmp]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export PYTHONDONTWRITEBYTECODE=1
exec python3 "$HERE/lib/v2/verify_tasks.py" "$@"
