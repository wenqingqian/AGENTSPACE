#!/usr/bin/env bash
# Shared helpers for the AGENTSPACE benchmark harness (dev-only).
# Sourced by run-bench.sh and gate.sh; not deployed with the plugin.

set -euo pipefail

BENCH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$BENCH_ROOT/.." && pwd)"
STATE_FILE="$BENCH_ROOT/state/benchmarked.json"
MANIFEST="$REPO_ROOT/.zcode-plugin/plugin.json"

die() { echo "error: $*" >&2; exit 2; }
warn() { echo "warn: $*" >&2; }
info() { echo "== $*"; }

# current_version: read the plugin version from the repo manifest.
current_version() {
  python3 - "$MANIFEST" <<'PY'
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        print(json.load(fh)["version"])
except Exception as exc:  # noqa: BLE001 - surface a usable message
    print("error: cannot read %s: %s" % (sys.argv[1], exc), file=sys.stderr)
    raise SystemExit(2)
PY
}

# release_key X.Y.Z -> X.Y (the benchmark's "major release" unit).
release_key() {
  python3 - "$1" <<'PY'
import sys
parts = sys.argv[1].split(".")
print(".".join(parts[:2]) if len(parts) >= 2 else sys.argv[1])
PY
}

# version_gt A B: exit 0 when A > B.
version_gt() {
  python3 - "$1" "$2" <<'PY'
import sys
def v(s):
    return tuple(int(p) for p in s.split("."))
raise SystemExit(0 if v(sys.argv[1]) > v(sys.argv[2]) else 1)
PY
}

# installed_plugin_version: best-effort read of the active agentspace plugin
# cache path from `zcode plugins list`; empty when the CLI is unavailable.
installed_plugin_version() {
  local out
  command -v node >/dev/null 2>&1 || return 0
  [ -f "${BENCH_ZCODE_BIN:-/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs}" ] || return 0
  out="$(node "${BENCH_ZCODE_BIN:-/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs}" plugins list 2>/dev/null || true)"
  printf '%s\n' "$out" | python3 -c '
import re, sys
versions = set()
for line in sys.stdin:
    for m in re.finditer(r"/agentspace/agentspace/([0-9]+\.[0-9]+\.[0-9]+)", line):
        versions.add(m.group(1))
if versions:
    print(max(versions, key=lambda s: tuple(int(x) for x in s.split("."))))
'
}

# zcode_version: record the CLI version when available.
zcode_version() {
  local bin="${BENCH_ZCODE_BIN:-/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs}"
  command -v node >/dev/null 2>&1 || return 0
  [ -f "$bin" ] || return 0
  node "$bin" version 2>/dev/null | tr -d '\r' | tail -n 1 || true
}

# task_ids: print every task id that has a meta.json, sorted.
task_ids() {
  find "$BENCH_ROOT/tasks" -mindepth 2 -maxdepth 2 -name meta.json 2>/dev/null \
    | sed 's|/meta.json$||' | xargs -n 1 basename 2>/dev/null | sort
}

# task_meta_field <task-id> <field>: print a scalar field (default empty).
task_meta_field() {
  python3 - "$BENCH_ROOT/tasks/$1/meta.json" "$2" <<'PY'
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        value = json.load(fh).get(sys.argv[2], "")
    print(value)
except Exception:
    print("")
PY
}

# is_perf <task-id>: exit 0 when the task is a performance task.
is_perf() {
  [ "$(task_meta_field "$1" type)" = "perf" ]
}

# task_track <task-id>: "main" (default) or "handoff".
task_track() {
  local t
  t="$(task_meta_field "$1" track)"
  printf '%s\n' "${t:-main}"
}

# task_handoff_minutes <task-id> <a|b> <total-minutes>: session split for a
# handoff task; meta.handoff.session_{a,b}_minutes override, else split total.
task_handoff_minutes() {
  python3 - "$BENCH_ROOT/tasks/$1/meta.json" "$2" "$3" <<'PY'
import json, sys
try:
    meta = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    meta = {}
total = int(sys.argv[3])
handoff = meta.get("handoff") or {}
a = handoff.get("session_a_minutes")
b = handoff.get("session_b_minutes")
if not isinstance(a, int) or a < 1:
    a = max(1, total // 2)
if not isinstance(b, int) or b < 1:
    b = max(1, total - a)
print(a if sys.argv[2] == "a" else b)
PY
}

# find_handoff_file <workdir>: newest finalized handoff_*.md under the skill's
# workspace/standalone roots (never .drafts); empty when none exists.
find_handoff_file() {
  python3 - "$1" <<'PY'
import glob, os, sys
root = sys.argv[1]
files = []
for directory in (os.path.join(root, "AGENTSPACE", "handoff"),
                  os.path.join(root, ".handoff"),
                  os.path.join(root, "handoff")):
    files.extend(glob.glob(os.path.join(directory, "handoff_*.md")))
print(max(files, key=os.path.getmtime) if files else "")
PY
}

# list_tasks: human-readable task inventory.
list_tasks() {
  python3 - "$BENCH_ROOT/tasks" <<'PY'
import json, os, sys
root = sys.argv[1]
rows = []
for name in sorted(os.listdir(root)):
    meta_path = os.path.join(root, name, "meta.json")
    if not os.path.isfile(meta_path):
        continue
    with open(meta_path, "r", encoding="utf-8") as fh:
        meta = json.load(fh)
    if meta.get("type") == "bugfix":
        detail = "%d bugs" % len(meta.get("bugs", []))
    else:
        detail = "target %sx" % meta.get("target_speedup", "?")
    rows.append((name, meta.get("type", "?"), meta.get("track") or "main", detail, meta.get("title", "")))
for row in rows:
    print("%-28s %-7s %-8s %-12s %s" % row)
print("\n%d task(s)" % len(rows))
PY
}

# validate_task_package <task-id>: fail fast before a long run starts.
validate_task_package() {
  local id="$1" dir="$BENCH_ROOT/tasks/$id"
  [ -f "$dir/meta.json" ] || die "$id: meta.json missing"
  [ -f "$dir/task.md" ] || die "$id: task.md missing"
  [ -d "$dir/fixture" ] || die "$id: fixture/ missing"
  [ -d "$dir/reference" ] || die "$id: reference/ missing"
  [ -f "$dir/grade.py" ] || die "$id: grade.py missing"
  [ ! -e "$dir/fixture/AGENTS.md" ] || die "$id: fixture contains AGENTS.md"
  [ ! -d "$dir/fixture/AGENTSPACE" ] || die "$id: fixture contains AGENTSPACE/"
  python3 - "$dir/meta.json" "$id" <<'PY' || die "$id: invalid meta.json"
import json, sys
meta = json.load(open(sys.argv[1], encoding="utf-8"))
if meta.get("id") != sys.argv[2]:
    raise SystemExit(1)
if meta.get("type") not in ("bugfix", "perf"):
    raise SystemExit(1)
if not isinstance(meta.get("timeout_minutes"), int) or meta["timeout_minutes"] < 1:
    raise SystemExit(1)
if meta.get("track", "main") not in ("main", "handoff"):
    raise SystemExit(1)
if meta["type"] == "bugfix" and not meta.get("bugs"):
    raise SystemExit(1)
if meta["type"] == "perf" and not isinstance(meta.get("target_speedup"), (int, float)):
    raise SystemExit(1)
handoff = meta.get("handoff")
if handoff is not None:
    if not isinstance(handoff, dict):
        raise SystemExit(1)
    for key in ("session_a_minutes", "session_b_minutes"):
        if key in handoff and (not isinstance(handoff[key], int) or handoff[key] < 1):
            raise SystemExit(1)
PY
  track="$(task_track "$id")"
  if [ "$track" = "handoff" ] && [ ! -f "$dir/handoff_brief.md" ]; then
    die "$id: handoff task needs handoff_brief.md"
  fi
}
