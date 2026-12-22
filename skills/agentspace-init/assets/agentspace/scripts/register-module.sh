#!/usr/bin/env bash
# Register a workspace module: insert its row in register.md.
#   register-module.sh <name> "purpose"           create <name>.md + <name>/
#   register-module.sh --adopt <name> ["purpose"] register a module that is
#       already in the workspace (a migration kept it, e.g. examples or tests
#       with content): nothing is created, only the register.md row.
# Agent must confirm with user before calling.
# Usage: register-module.sh <name> "purpose" | --adopt <name> ["purpose"]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

MODE="create"
if [ "${1:-}" = "--adopt" ]; then MODE="adopt"; shift; fi
NAME="${1:-}"
PURPOSE="${2:-}"
if [ "$MODE" = create ] && [ -z "$PURPOSE" ]; then
  as_die "Usage: register-module.sh <name> \"purpose\" | --adopt <name> [\"purpose\"]"
fi
[ -n "$NAME" ] || as_die "Usage: register-module.sh <name> \"purpose\" | --adopt <name> [\"purpose\"]"
[[ "$NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]] || as_die "Module name must be lowercase alphanumeric/hyphen: $NAME"

# Light-workspace guard (lib.sh): module registration extends the full
# workspace shape — refuse before any read or mutation.
as_require_module register.md register

DATE="$(as_today)"
REG_SEC="$(as_register_section "$AS_ROOT/register.md")"

if [ "$MODE" = adopt ]; then
  if [ ! -e "$AS_ROOT/$NAME.md" ] && [ ! -e "$AS_ROOT/$NAME" ]; then
    as_die "nothing to adopt: neither $NAME.md nor $NAME/ exists"
  fi
  if as_module_registered "$AS_ROOT/register.md" "$NAME" "$REG_SEC"; then
    as_die "module already registered: $NAME (register.md carries its row)"
  fi
  [ -n "$PURPOSE" ] || PURPOSE="existing module (migration-adopted; see its entry file)"
  if [ -f "$AS_ROOT/$NAME.md" ]; then LINK="[$NAME.md]($NAME.md)"; else LINK="-"; fi
  as_lock
  as_insert_row "$AS_ROOT/register.md" "$REG_SEC" \
    "| $NAME | $(as_cell "$PURPOSE") | $LINK | $DATE |"
  echo "Module adopted: $NAME (registered without creating anything)"
  as_commit_transition "module: adopt $NAME" register.md
  exit 0
fi

[ ! -e "$AS_ROOT/$NAME.md" ] && [ ! -e "$AS_ROOT/$NAME" ] || as_die "Module already exists: $NAME (use --adopt to register it)"

as_lock

mkdir -p "$AS_ROOT/$NAME"
touch "$AS_ROOT/$NAME/.gitkeep"

PH_NAME="$NAME" PH_PURPOSE="$PURPOSE" PH_DATE="$DATE" \
  as_fill_template "$AS_ROOT/templates/module-entry.md" "$AS_ROOT/$NAME.md"

as_insert_row "$AS_ROOT/register.md" "$REG_SEC" \
  "| $NAME | $(as_cell "$PURPOSE") | [$NAME.md]($NAME.md) | $DATE |"

echo "Module registered: $NAME.md + $NAME/ (entry template needs what/when/how)"
as_commit_transition "module: register $NAME" register.md "$NAME.md" "$NAME/.gitkeep"
