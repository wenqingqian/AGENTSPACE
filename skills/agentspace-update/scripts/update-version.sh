#!/usr/bin/env bash
set -euo pipefail

# update-version.sh — Write .agentspace-version.json in an explicit workspace.
# Usage: update-version.sh <PROJECT_ROOT> <version>
#
# <PROJECT_ROOT> is the directory containing AGENTSPACE/ — always explicit: an
# upward search from the current directory could select an unrelated ancestor
# workspace and stamp it with the wrong version.
#
# Semantics: installedAt is preserved across updates (created as today for a
# workspace without a marker), lastUpdatedAt is refreshed to today, and the file
# is replaced atomically — a crash must never leave an empty marker behind
# (doctor's version check reads an empty file as "no version" and passes).

usage() {
  printf 'Usage: update-version.sh <PROJECT_ROOT> <version>\n' >&2
  exit 3
}

[ "$#" -eq 2 ] || usage
PROJECT_ROOT="$1"
NEW_VER="$2"

if [ ! -d "$PROJECT_ROOT/AGENTSPACE/scripts" ]; then
  printf 'error: no AGENTSPACE workspace at %s (looked for AGENTSPACE/scripts/)\n' "$PROJECT_ROOT" >&2
  exit 1
fi
WS="$(cd -P "$PROJECT_ROOT/AGENTSPACE" && pwd -P)"
VERSION_FILE="$WS/.agentspace-version.json"

if ! printf '%s' "$NEW_VER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  printf 'error: invalid version "%s" — expected N.N.N\n' "$NEW_VER" >&2
  exit 1
fi

TODAY="$(date +%F)"

# Compare two strict N.N.N versions numerically: prints -1 / 0 / 1.
# Keep in sync with ul_ver_cmp in update-lib.sh — this script is deliberately standalone.
ver_cmp() {
  local a="$1" b="$2" i ai bi
  for i in 1 2 3; do
    case "$i" in
      1) ai="${a%%.*}"; bi="${b%%.*}" ;;
      2) ai="${a#*.}"; ai="${ai%%.*}"; bi="${b#*.}"; bi="${bi%%.*}" ;;
      3) ai="${a##*.}"; bi="${b##*.}" ;;
    esac
    ai=$((10#$ai)); bi=$((10#$bi))
    if [ "$ai" -lt "$bi" ]; then printf '%s\n' -1; return 0; fi
    if [ "$ai" -gt "$bi" ]; then printf '%s\n' 1; return 0; fi
  done
  printf '%s\n' 0
}

# Atomic write via same-dir tmp + mv.
write_version_file() {
  local tmp
  tmp="$(mktemp "${VERSION_FILE}.tmp.XXXXXX")" || { printf 'error: mktemp failed for %s\n' "$VERSION_FILE" >&2; exit 1; }
  cat > "$tmp" || { rm -f "$tmp"; printf 'error: cannot write %s\n' "$VERSION_FILE" >&2; exit 1; }
  mv "$tmp" "$VERSION_FILE"
}

printf 'Workspace: %s\n' "$WS"

if [ ! -f "$VERSION_FILE" ]; then
  write_version_file <<EOF
{
  "version": "$NEW_VER",
  "installedAt": "$TODAY",
  "lastUpdatedAt": "$TODAY"
}
EOF
  printf 'Created %s (v%s)\n' "$VERSION_FILE" "$NEW_VER"
  exit 0
fi

installed_at="$(grep '"installedAt"' "$VERSION_FILE" 2>/dev/null | sed 's/.*: *"//;s/".*//' || true)"
if [ -z "$installed_at" ] || [ "$installed_at" = "null" ]; then installed_at="$TODAY"; fi

existing_ver="$(grep -m1 '"version"' "$VERSION_FILE" 2>/dev/null | sed 's/.*"version"[[:space:]]*:[[:space:]]*"//; s/".*$//' || true)"
if printf '%s' "$existing_ver" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  if [ "$(ver_cmp "$existing_ver" "$NEW_VER")" = "1" ]; then
    printf 'error: refusing to lower the workspace version from %s to %s\n' "$existing_ver" "$NEW_VER" >&2
    exit 1
  fi
fi

write_version_file <<EOF
{
  "version": "$NEW_VER",
  "installedAt": "$installed_at",
  "lastUpdatedAt": "$TODAY"
}
EOF
printf 'Updated %s → v%s\n' "$VERSION_FILE" "$NEW_VER"
