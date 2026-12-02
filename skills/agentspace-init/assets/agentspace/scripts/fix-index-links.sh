#!/usr/bin/env bash
# Rewrite the Link column of the script-managed index tables to targets
# relative to the index file itself. plan/index.md, iterations/index.md and
# exp/index.md live in subdirectories; a workspace-root-relative target in
# them renders as plan/plan/... in a Markdown viewer even though it exists
# from the workspace root.
#
# Only the last cell of a table data row is touched; user result cells are
# left alone. A target already resolving from the index directory is kept, as
# is a target that resolves from neither place (doctor reports it as broken).
# Idempotent; --dry-run prints the changed files without writing.
#
# Usage: fix-index-links.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: fix-index-links.sh [--dry-run]" ;;
esac

as_lock
python3 - "$AS_ROOT" "$DRY" <<'PY'
import os
import posixpath
import re
import sys

root = os.path.abspath(sys.argv[1])
dry = sys.argv[2] == "1"
files = ("plan/index.md", "iterations/index.md", "exp/index.md")
link_re = re.compile(r"\]\(([^)\s]+)((?:\s+\"[^\"]*\")?)\)")
cell_split = re.compile(r"(?<!\\)\|")


def rewrite_line(line, index_rel):
    if not line.startswith("| ") or line.startswith("| ---"):
        return line, 0
    newline = "\n" if line.endswith("\n") else ""
    body = line[:-1] if newline else line
    if "\r" in body:
        return line, 0
    parts = cell_split.split(body)
    if len(parts) < 4 or not body.rstrip().endswith("|"):
        return line, 0
    cell = parts[-2]
    index_dir = posixpath.dirname(index_rel) or "."
    hits = 0

    def replace(match):
        nonlocal hits
        target = match.group(1)
        suffix = match.group(2)
        if target.startswith(("http://", "https://", "mailto:", "tel:", "#", "/")):
            return match.group(0)
        path, sep, anchor = target.partition("#")
        if not path:
            return match.group(0)
        if os.path.exists(os.path.join(root, index_dir, path)):
            return match.group(0)
        if not os.path.exists(os.path.join(root, path)):
            return match.group(0)
        relative = posixpath.relpath(path, index_dir)
        if relative == path:
            return match.group(0)
        hits += 1
        return "](" + relative + (sep + anchor) + suffix + ")"

    new_cell = link_re.sub(replace, cell)
    if new_cell == cell:
        return line, 0
    parts[-2] = new_cell
    return "|".join(parts) + newline, hits


changed = 0
for rel in files:
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        continue
    with open(path, "r", encoding="utf-8", newline="") as handle:
        lines = handle.readlines()
    total = 0
    out = []
    for line in lines:
        new_line, hits = rewrite_line(line, rel)
        total += hits
        out.append(new_line)
    if total:
        changed += 1
        print(("DRY-RUN " if dry else "CHANGED ") + rel + ": " + str(total) + " link(s)")
        if not dry:
            tmp = path + ".tmp.fix-links"
            with open(tmp, "w", encoding="utf-8", newline="") as handle:
                handle.writelines(out)
            os.replace(tmp, path)
if changed == 0:
    print("nothing")
PY
