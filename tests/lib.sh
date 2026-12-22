#!/usr/bin/env bash
# Test infrastructure for the AGENTSPACE regression suite (dev-only, NOT deployed).
# build_sandbox <tag>: creates /tmp/as-test-<tag>-XXXXXX/project/AGENTSPACE from the
# init assets (the mechanical output of init), initializes git in both host and
# workspace, and echoes the project root path. Tests operate on the sandbox copy —
# the plugin repo is never modified.

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSETS="$REPO/skills/agentspace-init/assets/agentspace"

fail() {
  echo "FAIL: $*" >&2
  echo "sandbox left at: ${SB:-<none>}" >&2
  exit 1
}

assert_ok() { "$@" || fail "command failed: $*"; }
assert_fails() { "$@" && fail "expected failure (exit 0): $*"; return 0; }
# `--` after grep flags: a pattern starting with `-` (e.g. "---") must not be
# parsed as an option — without it BSD grep errors and the && / || chain makes
# the assertion silently pass (v0.4.1 audit)
assert_contains() { grep -Fq -- "$2" "$1" || fail "expected '$2' in $1"; }
assert_not_contains() { grep -Fq -- "$2" "$1" && fail "unexpected '$2' in $1"; return 0; }
assert_output_contains() { printf '%s' "$1" | grep -Fq -- "$2" || fail "expected '$2' in command output"; }
assert_output_not_contains() { printf '%s' "$1" | grep -Fq -- "$2" && fail "unexpected '$2' in command output"; return 0; }

build_sandbox() {
  local tag="$1" sb
  sb="$(mktemp -d "/tmp/as-test-${tag}-XXXXXX")" || return 1
  mkdir -p "$sb/project"
  # run the REAL init script — the sandbox is the mechanical output of /agentspace-init
  (cd "$sb/project" && bash "$REPO/skills/agentspace-init/scripts/init-agentspace.sh" >/dev/null 2>&1) || return 1
  # host repo (for host-commit recording): init AFTER the workspace so the
  # workspace keeps its own .git; gitignore the nested workspace like a real host
  printf '/AGENTSPACE/\n' > "$sb/project/.gitignore"
  git -C "$sb/project" init -q -b main
  git -C "$sb/project" -c user.name=test -c user.email=test@test add -A >/dev/null 2>&1
  git -C "$sb/project" -c user.name=test -c user.email=test@test commit -qm init >/dev/null 2>&1
  echo "$sb/project"
}


# Populate one generated plan package with schema-valid contract/progress
# content. Usage: fill_plan_package <package-dir> <id> <title> <kind>
fill_plan_package() {
  local pkg="$1" id="$2" title="$3" kind="$4"
  case "$kind" in dev|dev-plan) kind="dev-plan" ;; exp|exp-plan) kind="exp-plan" ;; *) fail "unknown plan kind: $kind" ;; esac
  python3 - "$pkg" "$id" "$title" "$kind" "$(date +%F)" <<'PY'
from pathlib import Path
import sys
pkg, pid, title, kind, date = Path(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
if kind == "dev-plan":
    plan = f"""---
schema: agentspace.plan/v2
kind: dev-plan
id: {pid}
created: {date}
---

# plan:{pid} — {title}

## Goal

Complete the bounded development task.

## Context

The task has a clear, testable outcome.

## Scope

### In scope

The bounded development change.

### Out of scope

Unrelated modules.

## Constraints

Use the repository toolchain only.

## Change surface

repo: local change surface

## Approach

Implement and verify the bounded change.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | The requested change works | repository check |

## References

- None.
"""
    progress = f"""---
schema: agentspace.progress/v2
plan: {pid}
status: todo
updated: {date}
---

# Progress

## Current state

- Ready to start.

## Tasks

- [ ] T01 [AC-1] Exercise the plan lifecycle.

## Blockers and open questions

- None.

## Proposed contract changes

- None.

## Verification

| AC | Check | Result | Evidence |
| --- | --- | --- | --- |
| AC-1 | repository check | pending | - |

## Related iterations

- None.

## Outcome

- Pending.

## Log

- {date} created
"""
else:
    plan = f"""---
schema: agentspace.plan/v2
kind: exp-plan
id: {pid}
created: {date}
---

# plan:{pid} — {title}

## Goal

Answer one experiment question.

## Context

The experiment has a bounded goal.

## Scope

### In scope

One reproducible experiment goal.

### Out of scope

Unrelated measurements.

## Constraints

Use a fixed environment and protocol.

## Question

Does the treatment improve the target metric?

## Hypotheses

| ID | Hypothesis | Falsification |
| --- | --- | --- |
| H1 | The treatment improves the metric | The metric does not improve under the fixed protocol |

## Experiment design

Compare baseline and treatment with the same data, environment and measurement pipeline.

## Decision rules

| Outcome | Criterion | Action |
| --- | --- | --- |
| Better | Metric improves beyond the fixed threshold | Record support |
| Not better | Metric does not improve | Record rejection |

## Budget and stop conditions

Use one bounded round and stop on a reproducibility failure.

## Acceptance criteria

| ID | Criterion | Verification |
| --- | --- | --- |
| AC-1 | One round produces decision evidence | report and content index |

## References

- None.
"""
    progress = f"""---
schema: agentspace.progress/v2
plan: {pid}
status: todo
updated: {date}
---

# Progress

## Current state

- Ready to start.

## Rounds

| Round | Change / question | Config | Result | Evidence |
| --- | --- | --- | --- | --- |
| R1 | Baseline versus treatment | content/config/run1.yaml | pending | - |

## Blockers and open questions

- None.

## Proposed contract changes

- None.

## Verification

| AC | Check | Result | Evidence |
| --- | --- | --- | --- |
| AC-1 | report and content index | pending | - |

## Related iterations

- None.

## Outcome

- Pending.

## Log

- {date} created
"""
(pkg / "plan.md").write_text(plan)
(pkg / "progress.md").write_text(progress)
PY
}

# Create a schema-valid todo plan package from the real scripts and templates;
# sets READY_PLAN_ID/READY_PLAN_PKG/READY_PLAN_OUT for the caller.
make_plan_ready() {
  local ws="$1" title="$2" kind="${3:-dev-plan}"
  case "$kind" in dev|dev-plan) kind="dev-plan" ;; exp|exp-plan) kind="exp-plan" ;; *) fail "unknown plan kind: $kind" ;; esac
  READY_PLAN_OUT="$(bash "$ws/scripts/new-plan.sh" "$title" --kind "$kind")" || fail "new-plan failed"
  READY_PLAN_ID="$(printf '%s' "$READY_PLAN_OUT" | grep -o 'plan:[0-9]*' | cut -d: -f2)"
  [ -n "$READY_PLAN_ID" ] || fail "no plan id in new-plan output: $READY_PLAN_OUT"
  READY_PLAN_PKG="$(find "$ws/plan/todo" -mindepth 1 -maxdepth 1 -type d -name "$READY_PLAN_ID-*" -print -quit)"
  [ -n "$READY_PLAN_PKG" ] || fail "plan package missing for $READY_PLAN_ID"
  fill_plan_package "$READY_PLAN_PKG" "$READY_PLAN_ID" "$title" "$kind"
}
