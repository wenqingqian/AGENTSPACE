#!/usr/bin/env bash
# Rebuild the notes.md Takeaway cell from each note's `> Current:` line (or its
# Conclusion when Current is absent). notes.md stays the retrieval index; the
# note remains the source of truth. Missing rows are reported, never created;
# --dry-run writes nothing.
#
# Usage: refresh-note-index.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: refresh-note-index.sh [--dry-run]" ;;
esac

NOTES="$AS_ROOT/notes.md"
[ -f "$NOTES" ] || { echo "nothing"; exit 0; }
[ "$DRY" -eq 1 ] || as_lock

python3 - "$NOTES" "$AS_ROOT" "$DRY" <<'PY'
import glob
import os
import re
import sys

notes_path, root, dry = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3] == "1"


def strip_comments(value):
    return re.sub(r"<!--.*?-->", "", value, flags=re.S).strip()


def conclusion_line(text):
    in_section = False
    for line in text.splitlines():
        if re.match(r"^## Conclusion\s*$", line):
            in_section = True
            continue
        if in_section and line.startswith("## "):
            break
        if in_section:
            clean = strip_comments(line)
            if clean:
                return clean
    return ""


def current_of(path):
    text = open(path, "r", encoding="utf-8", errors="replace").read()
    for line in text.splitlines():
        if line.startswith("## "):
            break
        match = re.match(r"^>\s*Current\s*:\s*(.*)$", line)
        if match:
            value = strip_comments(match.group(1))
            if value:
                return value
    return conclusion_line(text)


rows = {}
by_base = {}
with open(notes_path, "r", encoding="utf-8", newline="") as handle:
    lines = handle.readlines()
for index, line in enumerate(lines):
    if not line.startswith("| ") or line.startswith("| ---"):
        continue
    body = line.rstrip("\n")
    parts = re.split(r"(?<!\\)\|", body)
    if len(parts) < 7:
        continue
    match = re.search(r"notes/([^)\]\s]+?\.md)", parts[6])
    if match:
        by_base[match.group(1)] = index

changed = 0
missing = 0
for path in sorted(glob.glob(os.path.join(root, "notes", "*.md"))):
    base = os.path.basename(path)
    current = current_of(path)
    if not current:
        continue
    if base not in by_base:
        print("MISSING " + base + ": no row in notes.md")
        missing += 1
        continue
    index = by_base[base]
    body = lines[index].rstrip("\n")
    parts = re.split(r"(?<!\\)\|", body)
    if len(parts) < 4:
        continue
    escaped = current.replace("|", "\\|").replace("\n", " ").strip()
    if parts[3].strip() == escaped:
        continue
    parts[3] = " " + escaped + " "
    lines[index] = "|".join(parts) + "\n"
    changed += 1
    print("UPDATED " + base)

if changed:
    print(("DRY-RUN " if dry else "CHANGED ") + "notes.md: " + str(changed) + " row(s)")
    if not dry:
        tmp = notes_path + ".tmp.refresh-note-index"
        with open(tmp, "w", encoding="utf-8", newline="") as handle:
            handle.writelines(lines)
        os.chmod(tmp, os.stat(notes_path).st_mode)
        os.replace(tmp, notes_path)
elif missing == 0:
    print("nothing")
PY
