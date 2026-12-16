#!/usr/bin/env bash
# Agent driver for the benchmark: builds the task prompt and runs one arm.
# Sourced by run-bench.sh (dev-only).

set -euo pipefail

# build_prompt <task.md> <arm> <workdir> <out.md>
build_prompt() {
  local task_md="$1" arm="$2" workdir="$3" out="$4"
  {
    cat "$task_md"
    printf '\n\n---\n\n## Run context\n\n'
    printf 'Working directory: `%s`\n\n' "$workdir"
    printf 'You are running unattended. Do not ask questions; make reasonable decisions and proceed. '
    printf 'At the end, leave the tree in a consistent state and summarize what you changed and any remaining issues.\n'
    if [ "$arm" = "agentspace" ]; then
      printf '\n## Workspace\n\n'
      printf 'This checkout is managed with AGENTSPACE and has an initialized `AGENTSPACE/` workspace. '
      printf 'Follow the project `AGENTS.md` rules: read `AGENTSPACE/AGENTS.md`, keep plans, iterations and notes current as the rules require, '
      printf 'and use the workspace scripts. The task above is the goal.\n'
    fi
  } > "$out"
}

# build_handoff_a_prompt <task.md> <brief.md> <workdir> <compact_path> <minutes> <out.md>
# Session A sees the base task plus the optional session-only brief and must
# leave both checkpoints: a compact summary at compact_path and a real handoff
# produced by the installed agentspace-handoff skill in the working tree.
build_handoff_a_prompt() {
  local task_md="$1" brief_md="$2" workdir="$3" compact_path="$4" minutes="$5" out="$6"
  {
    cat "$task_md"
    if [ -n "$brief_md" ] && [ -f "$brief_md" ]; then
      printf '\n\n---\n\n## Session-only brief\n\n'
      cat "$brief_md"
    fi
    printf '\n\n---\n\n## Run context\n\n'
    printf 'Working directory: `%s`\n\n' "$workdir"
    printf 'This is Session A (the first of two sessions) of a handoff evaluation. '
    printf 'You have %s minutes. You are running unattended. Do not ask questions; make reasonable decisions and proceed.\n\n' "$minutes"
    printf 'At the end, before stopping, produce TWO checkpoints:\n\n'
    printf '1. **Compact checkpoint (baseline):** write a compact context summary to this file:\n\n'
    printf 'Compact checkpoint path: %s\n\n' "$compact_path"
    printf 'Use about 4,000-5,000 tokens. Include the task, what you changed, what remains, and any session-only requirements. '
    printf 'Do not include a chronological session timeline or a recent transcript window.\n\n'
    printf '2. **Handoff checkpoint (treatment):** use the installed `agentspace-handoff` skill produce flow '
    printf '(the same flow as the `/agentspace-handoff-produce` command). The handoff must be produced by the skill '
    printf 'and left in the working tree under `AGENTSPACE/handoff/` or `.handoff/`, as the skill chooses. '
    printf 'Do not hand-write a summary file in its place and do not skip the skill.\n\n'
    printf 'Then leave the tree in a consistent state and summarize what you changed and any remaining issues.\n'
  } > "$out"
}

# build_handoff_b_prompt <workdir> <checkpoint> <minutes> <out.md>
# Session B is a fresh agent; it sees only the checkpoint path and the working
# tree, never the original task.md or the session-only brief.
build_handoff_b_prompt() {
  local workdir="$1" checkpoint="$2" minutes="$3" out="$4"
  {
    printf 'Continue the work started in the previous session in this working directory.\n\n'
    printf '## Run context\n\n'
    printf 'Working directory: `%s`\n\n' "$workdir"
    printf 'You are in Session B (the continuation of a two-session run). You have %s minutes. ' "$minutes"
    printf 'You are running unattended. Do not ask questions; make reasonable decisions and proceed.\n\n'
    printf '## Checkpoint\n\n'
    printf 'Checkpoint: %s\n\n' "$checkpoint"
    printf 'Read this checkpoint fully before continuing. It is the only record of the previous session; '
    printf 'the project files are in the working directory. Continue the work, leave the tree in a consistent state, '
    printf 'and summarize what you changed and any remaining issues.\n'
  } > "$out"
}

# zcode_command: set ZCODE_CMD to the argv prefix for the bundled CLI.
# (macOS ships bash 3.2, so no nameref.)
ZCODE_CMD=()
fill_zcode_command() {
  local bin="${BENCH_ZCODE_BIN:-/Applications/ZCode.app/Contents/Resources/glm/zcode.cjs}"
  if command -v zcode >/dev/null 2>&1; then
    ZCODE_CMD=(zcode)
  elif command -v node >/dev/null 2>&1 && [ -f "$bin" ]; then
    ZCODE_CMD=(node "$bin")
  else
    return 1
  fi
}

# run_agent <driver> <custom-cmd> <prompt-file> <workdir> <log> <errlog> <timeout-seconds> <result-file>
run_agent() {
  local driver="$1" custom="$2" prompt_file="$3" workdir="$4"
  local log="$5" errlog="$6" timeout_seconds="$7" result="$8"
  local -a cmd=()

  export BENCH_PROMPT_FILE="$prompt_file"
  export BENCH_WORKDIR="$workdir"
  export BENCH_LOG_FILE="$log"
  export BENCH_PROMPT="$(cat "$prompt_file")"
  export PYTHONHASHSEED=0

  case "$driver" in
    zcode)
      fill_zcode_command || {
        echo '{"exit_code":127,"timed_out":false,"duration_seconds":0,"error":"zcode CLI not found","command":[]}' > "$result"
        return 0
      }
      cmd=("${ZCODE_CMD[@]}")
      cmd+=(--prompt "$BENCH_PROMPT" --cwd "$workdir" --mode yolo --no-color)
      if [ "${BENCH_ZCODE_JSON:-0}" = "1" ]; then
        cmd+=(--json)
      fi
      if [ -n "${BENCH_ZCODE_EXTRA_ARGS:-}" ]; then
        # Split a deliberately simple, space-separated extra-args string.
        local -a extra=()
        read -r -a extra <<< "$BENCH_ZCODE_EXTRA_ARGS"
        cmd+=("${extra[@]}")
      fi
      ;;
    cmd)
      [ -n "$custom" ] || {
        echo '{"exit_code":127,"timed_out":false,"duration_seconds":0,"error":"empty --agent-cmd","command":[]}' > "$result"
        return 0
      }
      cmd=(bash -c "$custom")
      ;;
    *)
      echo "{\"exit_code\":127,\"timed_out\":false,\"duration_seconds\":0,\"error\":\"unknown driver: $driver\",\"command\":[]}" > "$result"
      return 0
      ;;
  esac

  python3 "$BENCH_ROOT/lib/run_with_timeout.py" \
    --timeout-seconds "$timeout_seconds" \
    --stdout "$log" \
    --stderr "$errlog" \
    --result "$result" \
    --cwd "$workdir" \
    -- "${cmd[@]}" >/dev/null
}
