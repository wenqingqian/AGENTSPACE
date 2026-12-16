#!/usr/bin/env bash
# Benchmark release gate: a release line (x.y) must be benchmarked once.
# Patch releases (x.y.z -> x.y.z+1) never trigger a run.
#
# Usage:
#   bash benchmark/lib/gate.sh status
#   bash benchmark/lib/gate.sh check        # exit 0 due, 3 not due, 2 error
#   bash benchmark/lib/gate.sh mark [--version X.Y.Z] [--run-dir DIR] [--tasks a,b] [--tracks main,handoff]
#
# The state file (benchmark/state/benchmarked.json) records the last release
# line that was benchmarked. `run-bench.sh` updates it after a completed run.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$HERE/common.sh"

cmd="${1:-status}"
shift || true

version="$(current_version)"
key="$(release_key "$version")"
state_key=""
state_version=""
state_baseline=0
state_tracks=""
if [ -f "$STATE_FILE" ]; then
  IFS=$'\t' read -r state_key state_version state_baseline state_tracks < <(python3 - "$STATE_FILE" <<'PY'
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        d = json.load(fh)
    print("%s\t%s\t%s\t%s" % (d.get("release_key", ""), d.get("version", ""),
                                "1" if d.get("baseline_introduced") else "0",
                                ",".join(d.get("tracks") or [])))
except Exception:
    print("\t\t0\t")
PY
  )
fi

case "$cmd" in
  status)
    echo "current:        v$version (release line $key)"
    if [ -n "$state_key" ]; then
      if [ "$state_baseline" = "1" ]; then
        echo "benchmark baseline: v$state_version (introduced; no official run yet)"
      else
        echo "last benchmark: v$state_version (release line $state_key; tracks: ${state_tracks:-?})"
      fi
    else
      echo "last benchmark: none"
    fi
    if [ -z "$state_key" ] || [ "$key" != "$state_key" ]; then
      if [ -n "$state_key" ] && ! version_gt "$version" "$state_version"; then
        echo "status:         not due (current release line is older than the benchmarked one)"
      else
        echo "status:         due"
      fi
    elif [ "$state_baseline" = "1" ]; then
      echo "status:         not due (benchmark introduced in $key; the next release line triggers a run)"
    else
      missing=""
      for track in main handoff; do
        case ",$state_tracks," in *",$track,"*) ;; *) missing="${missing:+$missing,}$track" ;; esac
      done
      if [ -n "$missing" ]; then
        echo "status:         due (release line $key is missing track(s): $missing)"
      else
        echo "status:         not due (same release line; patch releases are skipped)"
      fi
    fi
    ;;
  check)
    if [ -z "$state_key" ]; then
      echo "DUE release $key (no benchmark recorded)"
      exit 0
    fi
    if [ "$key" = "$state_key" ]; then
      if [ "$state_baseline" = "1" ]; then
        echo "NOT DUE release $key (benchmark introduced at v$state_version; first run is the next release line)"
      else
        missing=""
        for track in main handoff; do
          case ",$state_tracks," in *",$track,"*) ;; *) missing="${missing:+$missing,}$track" ;; esac
        done
        if [ -n "$missing" ]; then
          echo "DUE release $key (last benchmarked at v$state_version but track(s) missing: $missing)"
          exit 0
        fi
        echo "NOT DUE release $key (benchmarked at v$state_version)"
      fi
      exit 3
    fi
    if version_gt "$version" "$state_version"; then
      echo "DUE release $key (last benchmarked $state_key at v$state_version)"
      exit 0
    fi
    echo "NOT DUE release $key (current v$version is older than benchmarked v$state_version)"
    exit 3
    ;;
  mark)
    mark_version="$version"
    run_dir=""
    tasks=""
    tracks="main,handoff"
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --version) mark_version="${2:?}"; shift 2 ;;
        --run-dir) run_dir="${2:-}"; shift 2 ;;
        --tasks) tasks="${2:-}"; shift 2 ;;
        --tracks) tracks="${2:-}"; shift 2 ;;
        *) die "unknown mark option: $1" ;;
      esac
    done
    mark_key="$(release_key "$mark_version")"
    python3 - "$STATE_FILE" "$mark_version" "$mark_key" "$run_dir" "$tasks" "$tracks" <<'PY'
import datetime, json, os, sys
path, version, key, run_dir, tasks, tracks = sys.argv[1:7]
data = {
    "version": version,
    "release_key": key,
    "date": datetime.date.today().isoformat(),
    "run_dir": run_dir,
    "tasks": [t for t in tasks.split(",") if t],
    "tracks": [t for t in tracks.split(",") if t],
}
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
print("marked release line %s at v%s" % (key, version))
PY
    ;;
  *)
    die "usage: gate.sh status|check|mark [--version X.Y.Z] [--run-dir DIR] [--tasks a,b]"
    ;;
esac
