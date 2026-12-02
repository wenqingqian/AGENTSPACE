#!/usr/bin/env bash
# Move numeric plan rows that a pre-v1.8.1 new-plan.sh appended after the
# "## Base plans" heading back into the main Plans table. The main table is the
# first table in plan/index.md; the Base section is a separate table with
# different columns, so a numbered plan row under it renders with the Base
# columns and the main table stays header-only.
#
# Idempotent; --dry-run prints the change without writing. User rows and the
# Base rows are untouched.
#
# Usage: fix-plan-index.sh [--dry-run]
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: fix-plan-index.sh [--dry-run]" ;;
esac

REL="plan/index.md"
[ -f "$AS_ROOT/$REL" ] || { echo "nothing"; exit 0; }

as_lock
python3 - "$AS_ROOT/$REL" "$DRY" <<'PY'
import re
import sys

path = sys.argv[1]
dry = sys.argv[2] == "1"
with open(path, "r", encoding="utf-8", newline="") as handle:
    lines = handle.readlines()

heading = "## Base plans\n"
try:
    base_index = lines.index(heading)
except ValueError:
    print("nothing")
    raise SystemExit(0)

main = lines[:base_index]
base = lines[base_index:]
row_re = re.compile(r"^\| *([0-9]{4}) *\|")
separator_re = re.compile(r"^\|[ :|-]+\|\s*$")

moved = []
remaining = []
for line in base:
    match = row_re.match(line)
    if match:
        moved.append((match.group(1), line))
    else:
        remaining.append(line)

if not moved:
    print("nothing")
    raise SystemExit(0)

moved.sort(key=lambda item: item[0])
sep = None
for index, line in enumerate(main):
    if separator_re.match(line):
        sep = index
        break
if sep is None:
    print("error: plan/index.md has no main table separator", file=sys.stderr)
    raise SystemExit(1)

insert_at = sep
for index in range(sep + 1, len(main)):
    if main[index].startswith("## "):
        break
    if row_re.match(main[index]):
        insert_at = index

new_main = main[:insert_at + 1] + [line for _, line in moved] + main[insert_at + 1:]
out = new_main + remaining
if out == lines:
    print("nothing")
    raise SystemExit(0)

print(("DRY-RUN " if dry else "CHANGED ") + "plan/index.md: moved " + str(len(moved)) + " plan row(s) into the main table")
if not dry:
    tmp = path + ".tmp.fix-plan-index"
    with open(tmp, "w", encoding="utf-8", newline="") as handle:
        handle.writelines(out)
    import os
    os.replace(tmp, path)
PY
