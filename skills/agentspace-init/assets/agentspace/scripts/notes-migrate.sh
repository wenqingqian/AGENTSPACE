#!/usr/bin/env bash
# Add the lifecycle fields a v1.8.0 note lacks: `> Status: active` and a
# `> Current:` one-line conclusion (copied from the Conclusion section when the
# note has one). Existing non-empty values are never overwritten; --dry-run
# writes nothing.
#
# Usage: notes-migrate.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: notes-migrate.sh [--dry-run]" ;;
esac

[ -d "$AS_ROOT/notes" ] || { echo "nothing"; exit 0; }
[ "$DRY" -eq 1 ] || as_lock

python3 - "$AS_ROOT" "$DRY" <<'PY'
import glob
import os
import re
import sys

root = os.path.abspath(sys.argv[1])
dry = sys.argv[2] == "1"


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


def field_value(line, name):
    match = re.match(r"^>\s*" + re.escape(name) + r"\s*:\s*(.*)$", line)
    return strip_comments(match.group(1)) if match else None


changed = 0
for path in sorted(glob.glob(os.path.join(root, "notes", "*.md"))):
    with open(path, "r", encoding="utf-8", newline="") as handle:
        lines = handle.readlines()
    if not lines:
        continue
    header_end = len(lines)
    for index, line in enumerate(lines):
        if line.startswith("## "):
            header_end = index
            break
    header = lines[:header_end]
    body = lines[header_end:]
    status_index = None
    current_index = None
    for index, line in enumerate(header):
        if field_value(line, "Status") is not None:
            status_index = index
        if field_value(line, "Current") is not None:
            current_index = index
    conclusion = conclusion_line("".join(body))
    inserts = []
    if status_index is None:
        inserts.append("> Status: active\n")
    if current_index is None and conclusion:
        inserts.append("> Current: " + conclusion + "\n")
    elif current_index is not None:
        value = field_value(header[current_index], "Current") or ""
        if not value and conclusion:
            header[current_index] = "> Current: " + conclusion + "\n"
            inserts = []
    if not inserts and header == lines[:header_end]:
        continue
    # Insert missing fields after the last "> " header line (or after the H1).
    anchor = 0
    for index, line in enumerate(header):
        if line.startswith(">"):
            anchor = index + 1
    if anchor == 0 and header and header[0].startswith("#"):
        anchor = 1
    new_header = header[:anchor] + inserts + header[anchor:]
    new_lines = new_header + body
    if new_lines == lines:
        continue
    changed += 1
    rel = os.path.relpath(path, root)
    print(("DRY-RUN " if dry else "CHANGED ") + rel + ": " + (", ".join(
        ["Status" for line in inserts if line.startswith("> Status:")] +
        ["Current" for line in inserts if line.startswith("> Current:")]
    ) or "Current"))
    if not dry:
        tmp = path + ".tmp.notes-migrate"
        with open(tmp, "w", encoding="utf-8", newline="") as handle:
            handle.writelines(new_lines)
        os.chmod(tmp, os.stat(path).st_mode)
        os.replace(tmp, path)
if changed == 0:
    print("nothing")
PY
