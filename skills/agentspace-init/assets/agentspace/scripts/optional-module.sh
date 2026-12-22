#!/usr/bin/env bash
# Enable or disable a built-in on-demand module: data (shared inputs) or utils
# (reusable tools). The entry files are plugin-managed seeds in
# templates/entry-<name>.md.
#   enable   create the entry file and the module directory; refuses when the
#            module is already there.
#   disable  remove both — only when the module holds nothing: the entry table
#            carries no data rows and the directory holds no files besides
#            .gitkeep. Otherwise it names what is inside and refuses.
# Agent must confirm with the user before either action; full workspaces only
# (a light one expands first through /agentspace-update).
# Usage: optional-module.sh enable|disable <data|utils>
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

AS_STRIP_ARGS=()
for _a in "$@"; do
  if [ "$_a" = "--no-commit" ]; then AS_NO_COMMIT=1; else AS_STRIP_ARGS+=("$_a"); fi
done
set -- ${AS_STRIP_ARGS[@]+"${AS_STRIP_ARGS[@]}"}
unset AS_STRIP_ARGS _a

ACTION="${1:-}"
NAME="${2:-}"
rows=0
paths=""
case "$ACTION" in
  enable|disable) ;;
  *) as_die "Usage: optional-module.sh enable|disable <data|utils>" ;;
esac
case "$NAME" in
  data|utils) ;;
  *) as_die "Optional module must be data or utils: ${NAME:-<none>}" ;;
esac
# the light-workspace guard first: it decides whether the module exists at all
as_require_module iterations.md "$NAME"
[ -f "$AS_ROOT/templates/entry-$NAME.md" ] || as_die "seed missing: templates/entry-$NAME.md (plugin-managed)"

ENTRY="$AS_ROOT/$NAME.md"
DIR="$AS_ROOT/$NAME"

as_lock

if [ "$ACTION" = enable ]; then
  if [ -e "$ENTRY" ] || [ -e "$DIR" ]; then
    as_die "module already exists: $NAME — enable is for a workspace that does not have it"
  fi
  tmp="$(mktemp "$AS_TMPDIR/tmp.XXXXXXXX")"
  cat "$AS_ROOT/templates/entry-$NAME.md" > "$tmp"
  chmod 644 "$tmp"
  as_atomic_write "$ENTRY" "$tmp"
  mkdir -p "$DIR"
  touch "$DIR/.gitkeep"
  chmod 644 "$DIR/.gitkeep"
  echo "module enabled: $NAME.md + $NAME/ (register entries in $NAME.md, files under $NAME/)"
  as_commit_transition "$NAME: enable $NAME module" "$NAME.md"
  exit 0
fi

if [ ! -f "$ENTRY" ]; then
  as_die "module not present: $NAME.md"
fi
if ! rows="$(as_content_rows "$ENTRY")"; then
  as_die "cannot count the table rows of $ENTRY — refusing to disable the module"
fi
paths=""
if [ -d "$DIR" ]; then
  if ! paths="$(as_module_paths "$DIR")"; then
    as_die "cannot list $DIR — refusing to disable the module"
  fi
fi
if [ "$rows" -gt 0 ] || [ -n "$paths" ]; then
  {
    echo "refusing to disable $NAME — it holds content:"
    if [ "$rows" -gt 0 ]; then echo "  $rows registered row(s) in $NAME.md"; fi
    if [ -n "$paths" ]; then printf '%s\n' "$paths" | sed 's/^/  /'; fi
  } >&2
  as_die "move or delete the content first (or keep the module — an enabled module costs nothing)"
fi
# the register row goes first: if it cannot be removed nothing is deleted, so a
# disable never leaves a row that describes a module without either half
removed_row=0
if [ -f "$AS_ROOT/register.md" ]; then
  if as_remove_row_name "$AS_ROOT/register.md" "$(as_register_section "$AS_ROOT/register.md")" "$NAME"; then
    removed_row=1
  fi
fi
# the directory first: a directory that survives the check keeps its entry file
# too, and the message never claims a removal that did not happen
if [ -d "$DIR" ]; then
  rm -f "$DIR/.gitkeep"
  if ! rmdir "$DIR" 2>/dev/null; then
    as_die "$DIR still holds entries after the emptiness check — nothing was deleted; inspect it by hand"
  fi
fi
rm -f "$ENTRY" || as_die "cannot remove $ENTRY"
echo "module disabled: removed $NAME.md and $NAME/"
if [ "$removed_row" -eq 1 ]; then echo "removed the $NAME row from register.md"; fi
as_commit_transition "$NAME: disable $NAME module" "$NAME.md" "$NAME" register.md
