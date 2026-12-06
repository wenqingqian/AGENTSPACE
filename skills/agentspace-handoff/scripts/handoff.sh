#!/usr/bin/env bash
# Standalone entry for the handoff skill: resolve the shipped core, template and
# extractor, then delegate. In an AGENTSPACE project the default root is the
# ledger's handoff module; elsewhere it is ./.handoff.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$HERE/../../agentspace-init/assets/agentspace/scripts/handoff.sh"
TEMPLATE="$HERE/../../agentspace-init/assets/agentspace/templates/handoff.md"
EXTRACTOR="$HERE/handoff_extract.py"

if [ ! -f "$CORE" ]; then
  echo "error: handoff core not found: $CORE" >&2
  echo "run from an installed plugin tree, or use the workspace's AGENTSPACE/scripts/handoff.sh" >&2
  exit 1
fi
if [ ! -f "$TEMPLATE" ]; then
  echo "error: handoff template not found: $TEMPLATE" >&2
  exit 1
fi

if [ -d "$PWD/AGENTSPACE" ]; then
  DEFAULT_ROOT="$PWD/AGENTSPACE"
else
  DEFAULT_ROOT="$PWD/.handoff"
fi

exec bash "$CORE" --root "$DEFAULT_ROOT" --template "$TEMPLATE" --extractor "$EXTRACTOR" "$@"
