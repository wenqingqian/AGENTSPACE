# AGENTSPACE benchmark

A dev-only benchmark that measures whether AGENTSPACE improves a model's
completion rate on long-horizon software tasks. It is not part of the deployed
plugin.

The harness has two tracks:

- **main** — each task is run twice with the same model, prompt and time budget:
  **baseline** (the pristine fixture) and **agentspace** (the fixture plus a
  mechanically initialized `AGENTSPACE/` workspace and the generated root
  `AGENTS.md`). The difference between the two arms is the AGENTSPACE treatment.
- **handoff** — a two-session compact-vs-handoff comparison. One shared
  **Session A** works the task (and sees an optional session-only
  `handoff_brief.md`) and leaves two checkpoints: a 4–5k-token **compact**
  summary and a real **handoff** produced by the installed `agentspace-handoff`
  skill. Two fresh **Session B** arms continue from a copy of the Session A
  tree with only their checkpoint path and the working tree; they never see
  `task.md` or the brief. The task's hidden grader scores both arms.

Task families:

- **bugfix** — hidden per-bug tests; score = fixed bugs / injected bugs;
- **perf** — a hidden workload; score = speedup vs a pristine copy, gated on
  exact correctness.

`--track main|handoff|all` selects the track; `all` is the default, and an
official `--if-due` run evaluates both tracks. `--arm` applies to the main
track; the handoff track always runs `compact` and `handoff` arms.

## Quick start

```bash
# 1. Install the AGENTSPACE release under test into the ZCode CLI first.
#    The treatment arm loads the installed skills; a stale install confounds it.

# 2. Prove the task packages are sound (no model calls, ~1-2 min).
bash benchmark/verify-tasks.sh

# 3. Inspect the plan and the environment.
bash benchmark/run-bench.sh --list
bash benchmark/run-bench.sh --dry-run
bash benchmark/run-bench.sh --check

# 4. Official release-line run (all tasks, main + handoff tracks; marks the
#    gate on success only when both tracks are clean).
bash benchmark/run-bench.sh --if-due

# Research runs: more repeats, a subset, one track, or one main arm.
bash benchmark/run-bench.sh --tasks bugfix-config-cli,perf-inverted-index --repeats 3
bash benchmark/run-bench.sh --track handoff --tasks handoff-config-cli --repeats 2
bash benchmark/run-bench.sh --arm baseline --out /tmp/bench-baseline
```

Results land in `benchmark/results/<timestamp>-vX.Y.Z/` (gitignored):

```
meta.json                 # version, driver, model, warnings, tracks
runs/<task>/<arm>/r<N>/   # prompt, agent logs, diff, grader output, run.json
runs/<task>/sessionA/r<N>/ # handoff track: shared Session A prompt/logs/checkpoints
summary.json              # machine-readable aggregates (+ tracks.main / tracks.handoff)
report.md                 # human-readable report with main and handoff lifts
```

The console prints a compact summary; open `report.md` for the per-task tables,
validity table and method notes. An authoritative run also appends one compact
record to `benchmark/state/history.jsonl` (version, overall metrics, run
directory), so release lines can be compared after the large results directory
is cleaned up; the record is tracked, the logs are not.

## Release gate

The unit is the **release line** `x.y`, not the patch:

| Change | Benchmark? |
| --- | --- |
| `1.9.1` → `1.9.2` | no (patch) |
| `1.9.4` → `1.10.0` | yes (new release line) |
| `1.10.0` → `2.0.0` | yes (new release line) |

State lives in `benchmark/state/benchmarked.json`. At introduction it carries a
baseline marker (`v1.9.4`) so the first scheduled run is the next release line;
a clean official run replaces the marker with the run that was performed.
`run-bench.sh --if-due` runs only when the current line differs from the
recorded one and marks it when the run completes cleanly (every selected arm
has valid runs and no grader failures). `--mark` marks a run explicitly,
`--no-mark` never touches the state. `--check` exits 0 when due and 3 when not
due.

`new-version.sh` prints a reminder when it scaffolds a new release line, and
`verify-release.sh` prints a report-only benchmark note when the line is due.
The gate is intentionally not a hard release failure: a benchmark needs hours
and a model, so the release owner decides when to spend that, but the reminder
and the state file make skipping a deliberate act.

## Task inventory

| Task | Type | Long-horizon content |
| --- | --- | --- |
| `bugfix-config-cli` | bugfix | layered config precedence, deep merge, env coercion, path resolution, CLI overrides |
| `handoff-config-cli` | handoff/bugfix | configkit bugs + a session-only deferred `--explain` requirement checked by the hidden grader |
| `handoff-taskqueue` | handoff/bugfix | taskqueue bugs + a session-only deferred `stats()["total"]` requirement checked by the hidden grader |
| `bugfix-http-router` | bugfix | routing, path params, query decoding, middleware order, JSON/errors, HEAD |
| `bugfix-taskqueue` | bugfix | leases, retries/backoff, dedup, priorities, dead-letter, crash recovery |
| `bugfix-csv-ledger` | bugfix | RFC4180, BOM/CRLF, locales, money, duplicates, dates, category rules |
| `bugfix-cache` | bugfix | LRU order, TTL boundary, stats, single-flight, size accounting |
| `perf-inverted-index` | perf | tokenization, inverted index, top-k, exact scoring |
| `perf-log-etl` | perf | single-pass JSONL analytics, grouping, percentiles, top-N |
| `perf-graph-query` | perf | adjacency/CSR, deque BFS, components, bidirectional BFS |
| `perf-sqlite-report` | perf | N+1 queries to indexed SQL aggregation, integer money |
| `perf-scheduler` | perf | weighted interval scheduling, sweep + heap + bisect |

Each task's `meta.json` records its type, budget, bug list or target speedup.
`fixture/` is what the agent sees; `reference/` is the solved copy used only to
prove the task is solvable; `grade.py` is the hidden grader. See
[`CONTRACT.md`](CONTRACT.md) for the author contract and the exact grader JSON.

## What is measured

Bugfix:

- **micro fix rate** — total bugs fixed / total injected bugs (primary);
- **full-fix rate** — runs that fixed every bug;
- **normalized completion** — per-run fix rate, averaged per task.

Performance:

- **speedup** — pristine median / candidate median on a hidden workload,
  measured in fresh subprocesses with alternating runs;
- **target pass rate** — fraction of runs reaching the task's target;
- **normalized completion** — `min(speedup / target, 1)`, 0 when correctness
  fails.

Headline **normalized task completion** averages the per-task normalized score
with equal task weight, so bugfix and performance tasks contribute equally. The
report shows the treatment − baseline difference in percentage points. A
positive lift means the AGENTSPACE arm completed more of the benchmark; a
negative lift means the workspace overhead cost more than it saved.

Handoff track:

- **compact vs handoff** — the same hidden grader scores both Session B arms;
  the report shows per-task fixed counts, fix-rate lift (handoff − compact),
  normalized completion, checkpoint bytes, handoff-skill provenance and
  validity.
- **Session A is shared** across the two arms, and each repeat's Session B arms
  start from an identical copy of the Session A tree.
- **Checkpoint provenance** — `handoff skill used` is true only when Session A
  left a finalized `handoff_*.md` under the skill's `AGENTSPACE/handoff/` or
  `.handoff/` output location; the tree copy removes those artifacts before
  either Session B starts, so the checkpoint path in the prompt is the only
  channel.
- A missing compact or handoff checkpoint marks that arm `checkpoint_missing`
  (invalid), so a release run cannot be marked clean on a missing handoff.
- `compact` is a prompt-driven 4–5k-token lossy summary, not the platform's
  native compact; this is a reproducible baseline for checkpoint content, not a
  claim about a specific host's compact implementation.

Agent timeouts are graded on the partial tree and count as real outcomes.
Grader failures are excluded from the metrics and counted in the validity
table, because an infrastructure failure says nothing about the treatment.

## Fairness rules

- Main-track arms use the same fixture, model, prompt footer, tool availability and
  wall-clock budget; handoff-track arms share Session A and use the same
  Session B budget from `meta.handoff` (or a split of `timeout_minutes`).
- The treatment arm runs the repository's real
  `skills/agentspace-init/scripts/init-agentspace.sh`; the generated workspace
  and `AGENTS.md` are the treatment, not a hand-written hint.
- The baseline fixture must not contain `AGENTS.md` or `AGENTSPACE/`; the runner
  refuses to start otherwise. Work trees live under `/tmp`, outside the plugin
  repository, so the repository's own `AGENTS.md` cannot leak into either arm.
- The task prompt and the hidden grader are outside the sandbox. The agent sees
  only the fixture and its own prompt.
- Performance correctness is a hard gate: a fast wrong answer scores 0.
- The installed plugin must match the repo version. The runner records both and
  warns on a mismatch; a mismatch means the model may be following the skills of
  a different release.

## Integrity boundary

The harness is a controlled comparison, not an adversarial sandbox. The agent
runs with the normal tool set and can read the filesystem; a deliberately
cheating agent could search for the benchmark directory and read `grade.py` or
`reference/`. The task prompt does not mention those paths and the sandbox is
outside the repository, but for a high-stakes evaluation run the benchmark
under a dedicated user or container where the plugin repository (and therefore
`benchmark/tasks/`) is not readable by the agent. The hidden tests and the
hidden workload are separate from the visible suite either way, so ordinary
overfitting to the visible tests does not inflate the score.

## Cost and hygiene

- A full run is 10 tasks × 2 arms × repeats agent sessions. With a 90-minute
  budget per task and one repeat, budget up to ~30 agent-hours in the worst case
  (most tasks finish much sooner). Use `--repeats 3` only for research, not for
  the release gate.
- Run on an idle machine: performance medians are sensitive to background load.
- Do not change the model between the two arms. The CLI uses its configured
  default model; `--model` only records a label in the report.
- `--resume` skips completed runs in an existing `--out` directory. `--keep-work`
  keeps the `/tmp` sandboxes for debugging; they are deleted otherwise.
- Results are gitignored; `state/benchmarked.json` is tracked.

## Agent driver

The default driver invokes the bundled ZCode CLI:

```bash
node /Applications/ZCode.app/Contents/Resources/glm/zcode.cjs \
  --prompt "$(cat prompt.md)" --cwd "$work" --mode yolo --no-color
```

Override with:

- `BENCH_ZCODE_BIN` — path to `zcode.cjs`, or put a `zcode` executable on `PATH`;
- `BENCH_ZCODE_JSON=1` — add `--json`;
- `BENCH_ZCODE_EXTRA_ARGS` — extra space-separated flags.

Any other agent can be used with a command template; the runner exports
`BENCH_PROMPT`, `BENCH_PROMPT_FILE`, `BENCH_WORKDIR` and `BENCH_LOG_FILE`, runs
the command in the work tree, captures stdout/stderr, and enforces the same
timeout:

```bash
bash benchmark/run-bench.sh \
  --driver cmd \
  --agent-cmd 'my-agent --prompt "$BENCH_PROMPT" --workdir "$BENCH_WORKDIR"'
```

## Adding a task

1. Read [`CONTRACT.md`](CONTRACT.md).
2. Create `benchmark/tasks/<id>/{meta.json,task.md,fixture,reference,grade.py}`.
   For a handoff task also add `handoff_brief.md` and set `"track": "handoff"`
   (plus optional `meta.handoff.session_a_minutes/session_b_minutes`).
3. Run `python3 benchmark/lib/verify-task.py --task-dir benchmark/tasks/<id>`.
4. Add a row to the inventory table above and extend the release run; do not
   silently change an existing task between releases — a changed fixture breaks
   cross-release comparisons. Add a new task instead, or bump the benchmark
   harness version and document the break.

## Files

```
benchmark/
  CONTRACT.md              task-author contract
  README.md                this document
  run-bench.sh             runner (selection, arms, sandboxes, grading)
  verify-tasks.sh          verify all task packages
  aggregate.py             summary.json + report.md
  lib/common.sh            repo paths, version and task helpers
  lib/gate.sh              release-line gate (status/check/mark)
  lib/driver.sh            prompt builder and agent drivers
  lib/run_with_timeout.py  process-group timeout wrapper
  lib/record_run.py        compose run.json from artifacts
  lib/verify-task.py       task-package verifier
  state/benchmarked.json   last benchmarked release line
  state/history.jsonl      one compact record per authoritative run (created on first run)
  tasks/<id>/              long-horizon tasks (10 main + 2 handoff)
```
