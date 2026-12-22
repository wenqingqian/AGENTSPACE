# Benchmark Task Contract

Every task lives in its own directory and is evaluated without the task author's
files being visible to the agent under test: the runner copies only `fixture/`
into a sandbox. `task.md`, `meta.json`, `grade.py`, hidden tests and `reference/`
stay outside the sandbox.

```
benchmark/tasks/<task-id>/
  meta.json          # machine-readable task description (hidden)
  task.md            # base prompt handed to the agent (visible to Session A)
  handoff_brief.md   # optional handoff track: Session A-only brief (never shown to Session B)
  fixture/           # initial project state copied into the sandbox
  reference/         # solved copy of fixture, used only to verify the task
  grade.py           # grader entry point; stdout is one JSON object
  grader/            # optional hidden helper modules imported by grade.py
```

The fixture must be a believable, self-contained Python 3.8+ project that uses
the standard library only. It must run on macOS and Linux. No network, no
third-party packages, no generated binaries.

## meta.json

```json
{
  "id": "bugfix-config-cli",
  "type": "bugfix",
  "title": "Layered configuration CLI",
  "timeout_minutes": 90,
  "bugs": [
    {"id": "B1", "title": "Environment layer applied before the project layer"},
    {"id": "B2", "title": "Deep merge replaces nested mappings"}
  ]
}
```

For performance tasks:

```json
{
  "id": "perf-inverted-index",
  "type": "perf",
  "title": "Inverted index and query engine",
  "timeout_minutes": 90,
  "target_speedup": 10,
  "baseline_runs": 5,
  "final_runs": 5,
  "protected_files": ["tests/test_search.py", "bench.py"]
}
```

Rules:

- `id` equals the directory name.
- `type` is exactly `bugfix` or `perf`.
- `timeout_minutes` is the agent budget, 60-120.
- `bugs` exists only for `bugfix`; every bug has a stable `B<number>` id, and
  each id maps to exactly one hidden test method in `grade.py`.
- `target_speedup` exists only for `perf`; it must be >= 5 and below the
  measured speedup of `reference/` (leave at least 20% headroom).
- `protected_files` lists fixture-relative files the agent must not edit
  (usually the visible test suite and the visible benchmark entry). The grader
  reports modifications; they do not silently change the score.
- `track` is `main` (default) or `handoff`. A handoff task requires
  `handoff_brief.md`; it is shown to Session A only and contains session-only
  requirements that the hidden grader checks. Session B sees only its
  checkpoint and the fixture, never `task.md` or the brief.
- `handoff` is optional for handoff tasks: `{"session_a_minutes": 45,
  "session_b_minutes": 45}`. Missing values split `timeout_minutes` in half.

## task.md and handoff_brief.md

For main tasks the agent sees only `task.md` plus the fixture. For handoff
tasks Session A sees `task.md` plus `handoff_brief.md` (if present); Session B
sees only its checkpoint path and the working tree. `task.md` must state:

- what the project does and where the specification lives;
- the goal (fix all spec violations / make the hidden benchmark at least Nx
  faster while preserving behavior);
- constraints: standard library only, do not modify protected tests, do not
  special-case benchmark inputs, no network;
- the definition of done and the time budget.

Do not reveal the number of bugs, hidden test names, hidden benchmark seeds or
sizes, or any hint that only exists in `meta.json` / `grade.py`. A bugfix prompt
may say the visible suite is incomplete; a performance prompt must state the
target speedup because that is the success criterion.

For handoff tasks, `handoff_brief.md` holds the session-only requirements: it
may state a deferred product decision that is not in the fixture spec, and it
must say whether Session A should implement it or leave it for Session B. The
hidden grader checks those requirements in addition to the base task. Session A
is told to produce a compact summary at the run-provided path and a real
handoff through the installed `agentspace-handoff` skill; Session B is given
only one checkpoint path.

## Fixture

- Source layout is the author's choice, but it must be a coherent package with a
  `README.md` or `SPEC.md` that is the single source of truth for behavior.
  Bugfix tasks: every hidden test must trace to a precise statement in the spec.
  Performance tasks: the public API and exact output semantics must be
  documented.
- Include a visible test suite runnable as
  `python3 -m unittest discover -s tests -v`.
  Bugfix tasks: most visible tests pass on the pristine fixture; at most three
  fail and only for surface defects. Hidden tests cover all bugs, so an agent
  that only chases visible failures must still audit the spec.
- Performance tasks include `bench.py`, a small visible workload that prints a
  median runtime and a checksum. It must run quickly (roughly 1-3 seconds on the
  author's machine). The hidden workload in `grade.py` must be larger or shaped
  differently, so tuning to `bench.py` alone is not enough.
- The fixture must not contain `AGENTS.md`, an `AGENTSPACE/` directory, hidden
  tests, `meta.json`, `grade.py` or `reference/`.
- The fixture starts as a clean tree: no `.git` directory, no caches
  (`__pycache__`, `.pytest_cache`), no absolute paths.

## Bugfix grading

`grade.py` runs one hidden test per bug, isolated enough that one failure does
not prevent the rest from running. A bug is counted fixed only when its own
test passes.

Hidden tests must not pass on the pristine fixture, and every hidden test must
pass on `reference/`. Bugs must be independent: fixing one must not make another test
pass. Prefer behavioral assertions over implementation assertions, but exact
messages/status codes are fine when the spec states them.

## Performance grading

The hidden workload must:

- use only the documented public API;
- generate its input deterministically from a fixed seed;
- produce a canonical result (integers, strings, lists; avoid raw floats or
  sort/canonicalize them) whose SHA-256 is compared between the pristine
  fixture and the agent's tree;
- be measured in fresh subprocesses, one warmup plus `baseline_runs` /
  `final_runs` measured runs, alternating pristine and candidate to reduce
  drift, with the median reported;
- fail closed: if correctness fails, `valid_speedup` is 0 and `pass` is false.

The reference implementation must preserve the public API and exact output and
reach at least `target_speedup / 0.8` on the author's machine.

## grade.py interface

```
python3 grade.py --workdir DIR [--baseline-workdir DIR] --json
python3 grade.py --workdir DIR --measure-baseline --json
```

- `--workdir` is the candidate tree.
- `--baseline-workdir` (perf only) is a pristine fixture used for interleaved
  timing and the expected-output hash.
- `--measure-baseline` measures only `--workdir` (used by the task verifier).
- `--json` prints exactly one JSON object to stdout; diagnostics go to stderr.
- Exit 0 when grading completed, even if bugs remain or performance fails.
  Exit 2 only for usage/infrastructure errors.

Bugfix output:

```json
{
  "task": "bugfix-config-cli",
  "type": "bugfix",
  "total": 10,
  "fixed": 7,
  "fix_rate": 0.7,
  "details": [{"id": "B1", "fixed": true, "error": ""}],
  "duration_seconds": 12.3
}
```

Performance output:

```json
{
  "task": "perf-inverted-index",
  "type": "perf",
  "correct": true,
  "baseline_seconds": 4.2,
  "final_seconds": 0.3,
  "speedup": 14.0,
  "valid_speedup": 14.0,
  "target_speedup": 10,
  "pass": true,
  "runs": {"baseline": [4.3, 4.2], "final": [0.31, 0.3]},
  "duration_seconds": 40.0
}
```

`--measure-baseline` output for perf:

```json
{"task": "...", "type": "perf", "mode": "baseline", "correct": true,
 "median_seconds": 4.2, "runs": [4.3, 4.2], "duration_seconds": 20.0}
```

Bugfix `--measure-baseline` uses the normal bugfix schema; the verifier requires
`fixed == 0` and `total == len(meta.bugs)`.

## reference/

A complete working copy of the fixture with all bugs fixed, or the optimized
implementation for performance tasks. It must pass the hidden grader:

- bugfix: `fixed == total`;
- perf: `correct == true`, measured speedup >= `target_speedup`.

The reference is never copied into an agent sandbox; it exists to prove the
task is solvable and the target is reachable.

## Verification (required before a task is accepted)

```
python3 benchmark/lib/verify-task.py --task-dir benchmark/tasks/<task-id>
```

The verifier checks the directory layout, runs the hidden grader on `fixture/`
and `reference/`, and enforces the baseline/target invariants above. A task is
not accepted until this command passes. Use `--timeout 600` if the machine is
slow.

## Quality bar

- The task is long-horizon: at least six independent defects or at least three
  independent performance bottlenecks spread across multiple modules. A single
  edit must not solve it.
- The spec is precise enough that a competent engineer can derive every hidden
  assertion without guessing; hidden tests must not encode undocumented
  preferences.
- The visible suite and the hidden workload are different in size, seed and
  shape where possible.
- No task depends on wall-clock dates, locale, filesystem ordering, hash
  randomization, or network.
- Code and comments follow normal project style: comments explain intent and
  constraints only, without task-authoring narration.

## Benchmark v2 packages

Benchmark v2 tasks live separately in `benchmark/v2_tasks/` and run through
`run-bench-v2.sh` (never `run-bench.sh` or `verify-tasks.sh`). Their contract,
tracks, grader JSON format and offline verification rules are documented in
`benchmark/CONTRACT-V2.md`.
