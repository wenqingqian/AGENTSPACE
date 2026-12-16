#!/usr/bin/env bash
# AGENTSPACE benchmark runner (dev-only).
#
# Runs long-horizon tasks in two arms:
#   baseline    — the fixture alone
#   agentspace  — the fixture plus an initialized AGENTSPACE workspace
# then grades each run with the task's hidden grader and writes a report.
#
# Release gate: --if-due runs only when the current release line (x.y) differs
# from benchmark/state/benchmarked.json; patch releases never trigger a run.
#
# Usage:
#   bash benchmark/run-bench.sh --list
#   bash benchmark/run-bench.sh --check
#   bash benchmark/run-bench.sh --dry-run
#   bash benchmark/run-bench.sh --if-due
#   bash benchmark/run-bench.sh --tasks bugfix-config-cli,perf-inverted-index --arm both --repeats 1
#   bash benchmark/run-bench.sh --driver cmd --agent-cmd 'my-agent --prompt "$BENCH_PROMPT" --cwd "$BENCH_WORKDIR"'
#
# See benchmark/README.md for the design and the full option list.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$HERE/lib/common.sh"
# shellcheck source=lib/driver.sh
. "$HERE/lib/driver.sh"

usage() {
  cat <<'EOF'
Usage: bash benchmark/run-bench.sh [options]

Selection:
  --tasks <all|id[,id...]>   tasks to run (default: all)
  --track <main|handoff|all> track to run (default: all; --if-due runs all)
                             main: baseline vs agentspace arms
                             handoff: shared Session A, then compact vs handoff
                               Session B arms; Session B sees only its checkpoint
  --arm <both|baseline|agentspace>  main-track arms to run (default: both)
  --repeats <n>              repeats per task/arm (default: 1)
  --list                     list tasks and exit
  --check                    print the release-gate status and exit
  --if-due                   run only when the release line (x.y) is due;
                             a completed run marks it benchmarked (all tracks
                             when --track is not given)
  --dry-run                  print the plan without running agents

Agent:
  --driver <zcode|cmd>       agent driver (default: zcode)
  --agent-cmd <template>     command for --driver cmd; reads BENCH_PROMPT,
                             BENCH_PROMPT_FILE, BENCH_WORKDIR, BENCH_LOG_FILE
                             from the environment
  --timeout-minutes <n>      override every task's agent budget
  --grade-timeout <seconds>  grader wall-clock limit (default: 600)

Output:
  --out <dir>                results directory (default: results/<timestamp>-vX.Y.Z)
  --resume                   skip runs whose run.json is already completed
  --keep-work                keep the /tmp sandboxes after the run
  --mark                     mark the current release line benchmarked
  --no-mark                  never update the gate state
  --model <name>             recorded in the report (the CLI uses its own model)
  -h, --help                 show this help

Environment:
  BENCH_ZCODE_BIN            path to zcode.cjs (default: macOS app bundle)
  BENCH_ZCODE_JSON=1         add --json to zcode prompt runs
  BENCH_ZCODE_EXTRA_ARGS     extra space-separated zcode flags
  BENCH_DRIVER, BENCH_AGENT_CMD, BENCH_MODEL  as their options
EOF
}

TASKS="all"
ARM="both"
TRACK="${BENCH_TRACK:-all}"
REPEATS=1
DRIVER="${BENCH_DRIVER:-zcode}"
AGENT_CMD="${BENCH_AGENT_CMD:-}"
TIMEOUT_MINUTES=""
GRADE_TIMEOUT=600
OUT_ROOT=""
IF_DUE=0
CHECK_ONLY=0
LIST_ONLY=0
DRY_RUN=0
RESUME=0
KEEP_WORK=0
MARK=0
NO_MARK=0
MODEL="${BENCH_MODEL:-}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --tasks) TASKS="${2:?--tasks needs a value}"; shift 2 ;;
    --track) TRACK="${2:?--track needs a value}"; shift 2 ;;
    --arm) ARM="${2:?--arm needs a value}"; shift 2 ;;
    --repeats) REPEATS="${2:?--repeats needs a value}"; shift 2 ;;
    --driver) DRIVER="${2:?--driver needs a value}"; shift 2 ;;
    --agent-cmd) AGENT_CMD="${2:?--agent-cmd needs a value}"; shift 2 ;;
    --timeout-minutes) TIMEOUT_MINUTES="${2:?--timeout-minutes needs a value}"; shift 2 ;;
    --grade-timeout) GRADE_TIMEOUT="${2:?--grade-timeout needs a value}"; shift 2 ;;
    --out) OUT_ROOT="${2:?--out needs a value}"; shift 2 ;;
    --if-due) IF_DUE=1; shift ;;
    --check) CHECK_ONLY=1; shift ;;
    --list) LIST_ONLY=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --resume) RESUME=1; shift ;;
    --keep-work) KEEP_WORK=1; shift ;;
    --mark) MARK=1; shift ;;
    --no-mark) NO_MARK=1; shift ;;
    --model) MODEL="${2:?--model needs a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done

if [ "$CHECK_ONLY" -eq 1 ]; then
  exec bash "$HERE/lib/gate.sh" check
fi
if [ "$LIST_ONLY" -eq 1 ]; then
  list_tasks
  exit 0
fi

case "$ARM" in baseline|agentspace|both) ;; *) die "--arm must be both, baseline or agentspace" ;; esac
case "$TRACK" in main|handoff|all) ;; *) die "--track must be main, handoff or all" ;; esac
if [ "$TRACK" = "handoff" ] && [ "$ARM" != "both" ]; then
  die "--arm applies to the main track; the handoff track always runs compact and handoff arms"
fi
case "$DRIVER" in zcode|cmd) ;; *) die "--driver must be zcode or cmd" ;; esac
if [ "$DRIVER" = "cmd" ] && [ -z "$AGENT_CMD" ]; then
  die "--driver cmd needs --agent-cmd (or BENCH_AGENT_CMD)"
fi
if ! [[ "$REPEATS" =~ ^[0-9]+$ ]] || [ "$REPEATS" -lt 1 ]; then
  die "--repeats must be a positive integer"
fi
if ! [[ "$GRADE_TIMEOUT" =~ ^[0-9]+$ ]] || [ "$GRADE_TIMEOUT" -lt 1 ]; then
  die "--grade-timeout must be a positive integer"
fi

if [ "$IF_DUE" -eq 1 ]; then
  if due_out="$(bash "$HERE/lib/gate.sh" check 2>&1)"; then
    echo "$due_out"
  else
    rc=$?
    echo "$due_out"
    if [ "$rc" -eq 3 ]; then
      echo "benchmark is not due; exiting (use without --if-due for an ad-hoc run)"
      exit 0
    fi
    die "release gate check failed"
  fi
fi

version="$(current_version)"
key="$(release_key "$version")"

all_ids=()
while IFS= read -r id; do
  [ -n "$id" ] && all_ids+=("$id")
done < <(task_ids)
[ "${#all_ids[@]}" -gt 0 ] || die "no tasks found under benchmark/tasks"

task_list=()
if [ "$TASKS" = "all" ]; then
  task_list=("${all_ids[@]}")
else
  IFS=',' read -r -a task_list <<< "$TASKS"
fi
[ "${#task_list[@]}" -gt 0 ] || die "empty task selection"
for id in "${task_list[@]}"; do
  [ -f "$HERE/tasks/$id/meta.json" ] || die "unknown task: $id"
  validate_task_package "$id"
done

main_tasks=(); handoff_tasks=()
for id in "${task_list[@]}"; do
  if [ "$(task_track "$id")" = "handoff" ]; then
    handoff_tasks+=("$id")
  else
    main_tasks+=("$id")
  fi
done
[ "$TRACK" = "main" ] && handoff_tasks=()
[ "$TRACK" = "handoff" ] && main_tasks=()
[ "${#main_tasks[@]}" -gt 0 ] || [ "${#handoff_tasks[@]}" -gt 0 ] || die "no tasks selected for track $TRACK"
selected_tasks=()
[ "${#main_tasks[@]}" -gt 0 ] && selected_tasks+=("${main_tasks[@]}")
[ "${#handoff_tasks[@]}" -gt 0 ] && selected_tasks+=("${handoff_tasks[@]}")

arms=()
if [ "${#main_tasks[@]}" -gt 0 ]; then
  if [ "$ARM" = "both" ]; then
    arms=(baseline agentspace)
  else
    arms=("$ARM")
  fi
fi
handoff_arms=()
if [ "${#handoff_tasks[@]}" -gt 0 ]; then
  handoff_arms=(compact handoff)
fi
main_tasks_csv=""
[ "${#main_tasks[@]}" -gt 0 ] && main_tasks_csv="$(IFS=,; echo "${main_tasks[*]}")"
handoff_tasks_csv=""
[ "${#handoff_tasks[@]}" -gt 0 ] && handoff_tasks_csv="$(IFS=,; echo "${handoff_tasks[*]}")"
tracks_csv=""
if [ "${#main_tasks[@]}" -gt 0 ]; then tracks_csv="main"; fi
if [ "${#handoff_tasks[@]}" -gt 0 ]; then tracks_csv="${tracks_csv:+$tracks_csv,}handoff"; fi
tasks_csv="$(IFS=,; echo "${selected_tasks[*]}")"
all_arms=()
[ "${#arms[@]}" -gt 0 ] && all_arms+=("${arms[@]}")
[ "${#handoff_arms[@]}" -gt 0 ] && all_arms+=("${handoff_arms[@]}")
arms_csv="$(IFS=,; echo "${all_arms[*]}")"
main_runs=$(( ${#main_tasks[@]} * ${#arms[@]} * REPEATS ))
handoff_runs=$(( ${#handoff_tasks[@]} * (1 + ${#handoff_arms[@]}) * REPEATS ))
runs_total=$(( main_runs + handoff_runs ))

installed="$(installed_plugin_version || true)"
zver="$(zcode_version || true)"
warnings=""
if [ -n "$installed" ] && [ "$installed" != "$version" ]; then
  warnings="installed agentspace plugin v$installed != repo v$version; install the plugin under test for a valid treatment"
elif [ -z "$installed" ]; then
  warnings="agentspace plugin not detected in the zcode CLI; the treatment only has the workspace, not the skills"
fi

if [ "$DRIVER" = "zcode" ] && ! fill_zcode_command; then
  die "zcode CLI not found; set BENCH_ZCODE_BIN or use --driver cmd"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "benchmark plan"
  echo "  repo version:      v$version (release line $key)"
  echo "  installed plugin:  ${installed:-not detected}"
  echo "  zcode:             ${zver:-not detected}"
  echo "  driver:            $DRIVER"
  echo "  track:             $tracks_csv"
  echo "  tasks:             ${#selected_tasks[@]} (${tasks_csv})"
  echo "  arms:              ${arms_csv}"
  echo "  repeats:           $REPEATS"
  echo "  agent runs:        $runs_total"
  [ -n "$warnings" ] && echo "  warning:           $warnings"
  for id in "${selected_tasks[@]}"; do
    printf '  - %-28s %-7s %-8s %s\n' "$id" "$(task_meta_field "$id" type)" "$(task_track "$id")" "$(task_meta_field "$id" title)"
  done
  exit 0
fi

run_root="${OUT_ROOT:-$HERE/results/$(date +%Y%m%d-%H%M%S)-v$version}"
mkdir -p "$run_root/runs"
started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

python3 - "$run_root/meta.json" "$version" "$key" "$started_at" "$DRIVER" "$AGENT_CMD" \
  "$MODEL" "$zver" "$installed" "$tasks_csv" "$arms_csv" "$REPEATS" "$warnings" <<'PY'
import json, sys
(path, version, key, started, driver, agent_cmd, model, zver, installed,
 tasks, arms, repeats, warnings) = sys.argv[1:14]
data = {
    "harness": "agentspace-bench",
    "harness_version": 1,
    "version": version,
    "release_key": key,
    "started_at": started,
    "finished_at": "",
    "driver": driver,
    "agent_cmd": agent_cmd,
    "model": model,
    "zcode_version": zver,
    "installed_plugin_version": installed,
    "tasks": [t for t in tasks.split(",") if t],
    "arms": [a for a in arms.split(",") if a],
    "tracks": [t for t in ("main", "handoff")
               if any(a in arms.split(",") for a in
                      (["baseline", "agentspace"] if t == "main" else ["compact", "handoff"]))],
    "repeats": int(repeats),
    "warnings": [w for w in warnings.splitlines() if w.strip()],
}
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PY

work_root="$(mktemp -d "${TMPDIR:-/tmp}/agentspace-bench.XXXXXX")"
cleanup() {
  if [ "$KEEP_WORK" -eq 0 ]; then
    rm -rf "$work_root"
  else
    echo "sandboxes kept at: $work_root"
  fi
}
trap cleanup EXIT

echo "benchmark v$version (release line $key)"
echo "  results: $run_root"
echo "  tracks:  $tracks_csv; tasks: ${#selected_tasks[@]}, arms: ${arms_csv}, repeats: $REPEATS, agent runs: $runs_total"
[ -n "$warnings" ] && warn "$warnings"
echo ""

run_index=0
for task in ${main_tasks[@]+"${main_tasks[@]}"}; do
  task_dir="$HERE/tasks/$task"
  task_type="$(task_meta_field "$task" type)"
  task_timeout="$(task_meta_field "$task" timeout_minutes)"
  [ -n "$TIMEOUT_MINUTES" ] && task_timeout="$TIMEOUT_MINUTES"
  if ! [[ "$task_timeout" =~ ^[0-9]+$ ]] || [ "$task_timeout" -lt 1 ]; then
    die "$task: invalid timeout_minutes: $task_timeout"
  fi
  timeout_seconds=$(( task_timeout * 60 ))

  for arm in ${arms[@]+"${arms[@]}"}; do
    for r in $(seq 1 "$REPEATS"); do
      run_index=$((run_index + 1))
      run_dir="$run_root/runs/$task/$arm/r$r"

      if [ "$RESUME" -eq 1 ] && [ -f "$run_dir/run.json" ]; then
        if python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("status") == "completed" else 1)' "$run_dir/run.json"; then
          echo "[$run_index/$runs_total] $task $arm r$r — skip (completed)"
          continue
        fi
      fi

      echo "[$run_index/$runs_total] $task $arm r$r — start (agent budget ${task_timeout}m)"
      mkdir -p "$run_dir"
      work="$work_root/$task/$arm/r$r/work"
      mkdir -p "$work"
      cp -R "$task_dir/fixture/." "$work/"

      if [ -e "$work/AGENTS.md" ] || [ -d "$work/AGENTSPACE" ]; then
        die "$task: fixture must not contain AGENTS.md or AGENTSPACE/"
      fi

      git -C "$work" init -q -b main 2>/dev/null || git -C "$work" init -q
      git -C "$work" config user.name "AGENTSPACE Benchmark"
      git -C "$work" config user.email "benchmark@agentspace.local"
      git -C "$work" add -A
      git -C "$work" commit -qm "benchmark: initial fixture"

      if [ "$arm" = "agentspace" ]; then
        if ! ( cd "$work" && bash "$REPO_ROOT/skills/agentspace-init/scripts/init-agentspace.sh" ) > "$run_dir/init.log" 2>&1; then
          die "$task: AGENTSPACE init failed (see $run_dir/init.log)"
        fi
        if ! grep -qxF '/AGENTSPACE/' "$work/.gitignore" 2>/dev/null; then
          printf '\n/AGENTSPACE/\n' >> "$work/.gitignore"
        fi
        git -C "$work" add -A
        git -C "$work" commit -qm "benchmark: initialize AGENTSPACE workspace"
      fi

      base_sha="$(git -C "$work" rev-parse HEAD)"

      pristine=""
      if [ "$task_type" = "perf" ]; then
        pristine="$work_root/$task/$arm/r$r/pristine"
        mkdir -p "$pristine"
        cp -R "$task_dir/fixture/." "$pristine/"
      fi

      build_prompt "$task_dir/task.md" "$arm" "$work" "$run_dir/prompt.md"
      run_started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

      run_agent "$DRIVER" "$AGENT_CMD" "$run_dir/prompt.md" "$work" \
        "$run_dir/agent.log" "$run_dir/agent.err" "$timeout_seconds" \
        "$run_dir/agent-result.json"

      run_finished="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

      # Capture the complete change set against the post-setup baseline,
      # including files the agent committed or created.
      if [ -d "$work/.git" ]; then
        git -C "$work" add -A >/dev/null 2>&1 || true
        git -C "$work" diff --cached "$base_sha" > "$run_dir/git.diff" 2>/dev/null || true
        git -C "$work" status --porcelain > "$run_dir/git.status" 2>/dev/null || true
      fi
      if [ -f "$work/AGENTS.md" ]; then
        cp "$work/AGENTS.md" "$run_dir/AGENTS.md" 2>/dev/null || true
      fi
      if [ "$arm" = "agentspace" ] && [ -d "$work/AGENTSPACE" ]; then
        mkdir -p "$run_dir/workspace"
        tar -C "$work" --exclude='AGENTSPACE/.git' -cf - AGENTSPACE 2>/dev/null \
          | tar -xf - -C "$run_dir/workspace" 2>/dev/null || true
      fi

      # Grade the resulting tree. A timed-out or crashed agent still gets
      # graded: partial work is a real outcome of the task.
      grade_args=(--workdir "$work" --json)
      if [ "$task_type" = "perf" ]; then
        grade_args+=(--baseline-workdir "$pristine")
      fi
      PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/lib/run_with_timeout.py" \
        --timeout-seconds "$GRADE_TIMEOUT" \
        --stdout "$run_dir/grade.stdout" \
        --stderr "$run_dir/grade.err" \
        --result "$run_dir/grade-result.json" \
        --cwd "$work" \
        -- python3 "$task_dir/grade.py" "${grade_args[@]}" >/dev/null 2>&1 || true

      status="completed"
      if [ ! -f "$run_dir/grade-result.json" ]; then
        status="grade_failed"
      else
        IFS=$'\t' read -r grade_exit grade_timeout grade_error < <(python3 - "$run_dir/grade-result.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("None\t1\tsetup")
else:
    print("%s\t%s\t%s" % (d.get("exit_code"), 1 if d.get("timed_out") else 0,
                          (d.get("error") or "").replace("\t", " ")))
PY
        )
        if [ "$grade_timeout" = "1" ]; then
          status="grade_timeout"
        elif [ "$grade_exit" != "0" ] || [ -n "$grade_error" ]; then
          status="grade_failed"
        fi
      fi

      python3 "$HERE/lib/record_run.py" \
        --out "$run_dir/run.json" \
        --task "$task" --type "$task_type" --arm "$arm" --repeat "$r" \
        --status "$status" \
        --agent-result "$run_dir/agent-result.json" \
        --grade-result "$run_dir/grade-result.json" \
        --grade-stdout "$run_dir/grade.stdout" \
        --git-diff "$run_dir/git.diff" \
        --base-sha "$base_sha" \
        --prompt "$run_dir/prompt.md" \
        --started-at "$run_started" --finished-at "$run_finished" \
        --version "$version" --plugin-version "$installed" \
        --warnings "$warnings"

      summary="$(python3 - "$run_dir/run.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
g = d.get("grade") or {}
if d.get("type") == "bugfix":
    tail = "fixed %s/%s" % (g.get("fixed", "?"), g.get("total", "?"))
elif g.get("correct") is not None:
    tail = "speedup %.2fx pass=%s" % (float(g.get("valid_speedup") or 0), g.get("pass"))
else:
    tail = "no grade"
print("%s; agent %ss%s; %s" % (d.get("status"), d.get("agent", {}).get("duration_seconds", "?"),
      " (TIMEOUT)" if d.get("agent", {}).get("timed_out") else "", tail))
PY
)"
      echo "          done: $summary"

      if [ "$KEEP_WORK" -eq 0 ]; then
        rm -rf "$work"
        [ -n "$pristine" ] && rm -rf "$pristine"
      fi
    done
  done
done

# ---------------- handoff track ----------------
# A handoff task runs one shared Session A, then two fresh Session B arms
# (compact and handoff). Session B sees only its checkpoint path and the work
# tree; the original task.md and session-only brief are never shown to it.
if [ "${#handoff_tasks[@]}" -gt 0 ]; then
  for task in "${handoff_tasks[@]}"; do
    task_dir="$HERE/tasks/$task"
    task_type="$(task_meta_field "$task" type)"
    task_timeout="$(task_meta_field "$task" timeout_minutes)"
    [ -n "$TIMEOUT_MINUTES" ] && task_timeout="$TIMEOUT_MINUTES"
    if ! [[ "$task_timeout" =~ ^[0-9]+$ ]] || [ "$task_timeout" -lt 1 ]; then
      die "$task: invalid timeout_minutes: $task_timeout"
    fi
    a_min="$(task_handoff_minutes "$task" a "$task_timeout")"
    b_min="$(task_handoff_minutes "$task" b "$task_timeout")"
    a_sec=$(( a_min * 60 ))
    b_sec=$(( b_min * 60 ))

    for r in $(seq 1 "$REPEATS"); do
      if [ "$RESUME" -eq 1 ]; then
        both_done=1
        for arm in "${handoff_arms[@]}"; do
          rd="$run_root/runs/$task/$arm/r$r"
          if [ ! -f "$rd/run.json" ] || ! python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("status") == "completed" else 1)' "$rd/run.json"; then
            both_done=0
          fi
        done
        if [ "$both_done" -eq 1 ]; then
          echo "[$run_index/$runs_total] $task handoff r$r — skip (completed)"
          continue
        fi
      fi

      shared_root="$run_root/runs/$task/sessionA/r$r"
      mkdir -p "$shared_root/checkpoints"
      shared_work="$work_root/$task/handoff/r$r/sessionA/work"
      mkdir -p "$shared_work"
      cp -R "$task_dir/fixture/." "$shared_work/"
      if [ -e "$shared_work/AGENTS.md" ] || [ -d "$shared_work/AGENTSPACE" ]; then
        die "$task: fixture must not contain AGENTS.md or AGENTSPACE/"
      fi
      git -C "$shared_work" init -q -b main 2>/dev/null || git -C "$shared_work" init -q
      git -C "$shared_work" config user.name "AGENTSPACE Benchmark"
      git -C "$shared_work" config user.email "benchmark@agentspace.local"
      git -C "$shared_work" add -A
      git -C "$shared_work" commit -qm "benchmark: initial fixture"
      base_sha="$(git -C "$shared_work" rev-parse HEAD)"

      compact_path="$shared_root/checkpoints/compact.md"
      run_index=$((run_index + 1))
      echo "[$run_index/$runs_total] $task sessionA r$r — start (budget ${a_min}m)"
      build_handoff_a_prompt "$task_dir/task.md" "$task_dir/handoff_brief.md" "$shared_work" \
        "$compact_path" "$a_min" "$shared_root/prompt.md"
      shared_started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      run_agent "$DRIVER" "$AGENT_CMD" "$shared_root/prompt.md" "$shared_work" \
        "$shared_root/agent.log" "$shared_root/agent.err" "$a_sec" \
        "$shared_root/agent-result.json"
      shared_finished="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

      handoff_src="$(find_handoff_file "$shared_work")"
      handoff_used=0
      if [ -n "$handoff_src" ] && [ -f "$handoff_src" ]; then
        cp "$handoff_src" "$shared_root/checkpoints/handoff.md"
        handoff_used=1
      fi
      # Neither arm may read the skill artifact from the tree: the checkpoint
      # path passed in the Session B prompt is the only channel.
      rm -rf "$shared_work/.handoff" "$shared_work/AGENTSPACE"
      rm -f "$shared_work"/handoff/handoff_*.md 2>/dev/null || true

      for arm in "${handoff_arms[@]}"; do
        run_dir="$run_root/runs/$task/$arm/r$r"
        mkdir -p "$run_dir"
        work="$work_root/$task/handoff/r$r/$arm/work"
        mkdir -p "$work"
        cp -R "$shared_work/." "$work/"
        checkpoint="$shared_root/checkpoints/$arm.md"
        if [ -f "$checkpoint" ]; then
          cp "$checkpoint" "$run_dir/checkpoint.md"
        fi
        run_index=$((run_index + 1))

        if [ ! -s "$checkpoint" ]; then
          echo "[$run_index/$runs_total] $task $arm r$r — checkpoint missing (skipped)"
          printf '{"exit_code":127,"timed_out":false,"duration_seconds":0,"error":"checkpoint missing: %s"}\n' "$arm" > "$run_dir/agent-result.json"
          python3 "$HERE/lib/record_run.py" \
            --out "$run_dir/run.json" \
            --task "$task" --type "$task_type" --arm "$arm" --repeat "$r" \
            --status "checkpoint_missing" \
            --agent-result "$run_dir/agent-result.json" \
            --base-sha "$base_sha" \
            --started-at "$shared_started" --finished-at "$shared_finished" \
            --version "$version" --plugin-version "$installed" \
            --warnings "$warnings" \
            --checkpoint "$checkpoint" \
            --session-a-result "$shared_root/agent-result.json" \
            --handoff-skill-used "$handoff_used"
          echo "          done: checkpoint_missing ($arm)"
          continue
        fi

        echo "[$run_index/$runs_total] $task $arm r$r — start (budget ${b_min}m)"
        build_handoff_b_prompt "$work" "$run_dir/checkpoint.md" "$b_min" "$run_dir/prompt.md"
        run_started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        run_agent "$DRIVER" "$AGENT_CMD" "$run_dir/prompt.md" "$work" \
          "$run_dir/agent.log" "$run_dir/agent.err" "$b_sec" \
          "$run_dir/agent-result.json"
        run_finished="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

        if [ -d "$work/.git" ]; then
          git -C "$work" add -A >/dev/null 2>&1 || true
          git -C "$work" diff --cached "$base_sha" > "$run_dir/git.diff" 2>/dev/null || true
          git -C "$work" status --porcelain > "$run_dir/git.status" 2>/dev/null || true
        fi

        pristine=""
        if [ "$task_type" = "perf" ]; then
          pristine="$work_root/$task/handoff/r$r/$arm/pristine"
          mkdir -p "$pristine"
          cp -R "$task_dir/fixture/." "$pristine/"
        fi
        grade_args=(--workdir "$work" --json)
        if [ "$task_type" = "perf" ]; then
          grade_args+=(--baseline-workdir "$pristine")
        fi
        PYTHONDONTWRITEBYTECODE=1 python3 "$HERE/lib/run_with_timeout.py" \
          --timeout-seconds "$GRADE_TIMEOUT" \
          --stdout "$run_dir/grade.stdout" \
          --stderr "$run_dir/grade.err" \
          --result "$run_dir/grade-result.json" \
          --cwd "$work" \
          -- python3 "$task_dir/grade.py" "${grade_args[@]}" >/dev/null 2>&1 || true

        status="completed"
        if [ ! -f "$run_dir/grade-result.json" ]; then
          status="grade_failed"
        else
          IFS=$'\t' read -r grade_exit grade_timeout grade_error < <(python3 - "$run_dir/grade-result.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("None\t1\tsetup")
else:
    print("%s\t%s\t%s" % (d.get("exit_code"), 1 if d.get("timed_out") else 0,
                          (d.get("error") or "").replace("\t", " ")))
PY
          )
          if [ "$grade_timeout" = "1" ]; then
            status="grade_timeout"
          elif [ "$grade_exit" != "0" ] || [ -n "$grade_error" ]; then
            status="grade_failed"
          fi
        fi

        python3 "$HERE/lib/record_run.py" \
          --out "$run_dir/run.json" \
          --task "$task" --type "$task_type" --arm "$arm" --repeat "$r" \
          --status "$status" \
          --agent-result "$run_dir/agent-result.json" \
          --grade-result "$run_dir/grade-result.json" \
          --grade-stdout "$run_dir/grade.stdout" \
          --git-diff "$run_dir/git.diff" \
          --base-sha "$base_sha" \
          --prompt "$run_dir/prompt.md" \
          --started-at "$run_started" --finished-at "$run_finished" \
          --version "$version" --plugin-version "$installed" \
          --warnings "$warnings" \
          --checkpoint "$run_dir/checkpoint.md" \
          --session-a-result "$shared_root/agent-result.json" \
          --handoff-skill-used "$handoff_used"

        summary="$(python3 - "$run_dir/run.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
g = d.get("grade") or {}
if d.get("type") == "bugfix":
    tail = "fixed %s/%s" % (g.get("fixed", "?"), g.get("total", "?"))
elif g.get("correct") is not None:
    tail = "speedup %.2fx pass=%s" % (float(g.get("valid_speedup") or 0), g.get("pass"))
else:
    tail = "no grade"
cp = d.get("checkpoint") or {}
print("%s; agent %ss%s; %s; checkpoint %s bytes; skill=%s" % (
    d.get("status"), d.get("agent", {}).get("duration_seconds", "?"),
    " (TIMEOUT)" if d.get("agent", {}).get("timed_out") else "", tail,
    cp.get("bytes", "?"), d.get("handoff_skill_used")))
PY
)"
        echo "          done: $summary"
        if [ "$KEEP_WORK" -eq 0 ]; then
          rm -rf "$work"
          [ -n "$pristine" ] && rm -rf "$pristine"
        fi
      done
      if [ "$KEEP_WORK" -eq 0 ]; then
        rm -rf "$work_root/$task/handoff/r$r"
      fi
    done
  done
fi

finished_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 - "$run_root/meta.json" "$finished_at" <<'PY'
import json, sys
path, finished = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
data["finished_at"] = finished
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PY

python3 "$HERE/aggregate.py" --results "$run_root"

if [ "$NO_MARK" -eq 0 ] && { [ "$MARK" -eq 1 ] || [ "$IF_DUE" -eq 1 ]; }; then
  clean=0
  if python3 - "$run_root/summary.json" "$arms_csv" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
for arm in sys.argv[2].split(","):
    info = data.get("overall", {}).get(arm)
    if not info or info.get("valid_runs", 0) <= 0 or info.get("grade_failures", 0) > 0:
        raise SystemExit(1)
raise SystemExit(0)
PY
  then
    clean=1
  fi
  if [ "$clean" -eq 1 ] || [ "$MARK" -eq 1 ]; then
    python3 - "$run_root/summary.json" "$HERE/state/history.jsonl" "$run_root" <<'PY'
import datetime, json, os, sys
summary = json.load(open(sys.argv[1], encoding="utf-8"))
meta = summary.get("meta", {})
record = {
    "date": datetime.date.today().isoformat(),
    "version": meta.get("version"),
    "release_key": meta.get("release_key"),
    "model": meta.get("model"),
    "driver": meta.get("driver"),
    "run_dir": sys.argv[3],
    "tasks": len(summary.get("tasks", {})),
    "tracks": meta.get("tracks", []),
    "runs_total": summary.get("runs_total"),
    "overall": summary.get("overall", {}),
    "handoff": (summary.get("tracks", {}).get("handoff", {}) or {}).get("overall", {}),
}
os.makedirs(os.path.dirname(sys.argv[2]), exist_ok=True)
with open(sys.argv[2], "a", encoding="utf-8") as fh:
    fh.write(json.dumps(record, ensure_ascii=False) + "\n")
PY
    bash "$HERE/lib/gate.sh" mark --version "$version" --run-dir "$run_root" --tasks "$tasks_csv" --tracks "$tracks_csv"
  else
    warn "run did not complete cleanly (missing arm data or grader failures); release line not marked"
    warn "inspect $run_root/report.md, then use gate.sh mark explicitly if the run is still authoritative"
  fi
fi

echo ""
echo "report: $run_root/report.md"
echo "summary: $run_root/summary.json"
