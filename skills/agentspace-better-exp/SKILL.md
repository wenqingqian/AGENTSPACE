---
name: agentspace-better-exp
description: "Experiment-design interrogation for AGENTSPACE exp-plan packages. Activate after the user confirms an experiment goal or asks to improve experiment design. Interview one question at a time across scope, baseline/control fairness, measurement accuracy, data completeness, reproducibility and stopping criteria; look up facts from the environment; enrollment always requires explicit user confirmation, never automatic; do not launch before consensus."
---

# Better Experiments (agentspace-better-exp)

> Experiment-specialized interrogation: align the experiment design with the user BEFORE the exp-plan starts. Workspace mechanics (`plan.md`, `progress.md`, `content/config/`, `content/runs/`, `report.md`) belong to the project's AGENTSPACE AGENTS.md — this skill owns the thinking discipline, not the file plumbing.

## 0. Iron rules

1. **Post-consent only** — this skill activates after the user confirms an experiment goal and an `exp-plan` package is proposed or explicitly requested. Enrollment always requires explicit user confirmation, never an automatic step. Never register routine correctness-verification runs.
2. **One question at a time** — wait for each answer before the next; every question carries your recommended answer (the interviewer is never a blank interrogator).
3. **Facts vs decisions** — anything readable from the environment (repo state, existing configs, the env.md environment, utils tools when enabled, prior notes/iterations) is looked up, never asked. Only genuine decisions go to the user.
4. **No launch before consensus** — the exp-plan is neither started nor run until the user confirms shared understanding. The confirmed `plan.md` sections Question, Hypotheses, Experiment design and Decision rules are the written proof.
5. **Coverage before depth** — every axis in §1 is touched at least once; an axis is skipped only when the user explicitly says it does not apply.

## 1. The five axes

Walk the axes in order — earlier answers unlock later questions. For each axis: state it, ask, recommend, record the confirmed answer.

### Axis 1 — Scope (fixed, explicit, reasonable)

- The one question this experiment answers; the fixed boundaries (datasets, models, environments, workloads); and what is explicitly OUT of scope. Results outside a fixed test scope are meaningless.
- Reasonableness — can this scope answer the question with the resources at hand (time, hardware, data)? A scope you cannot afford is a wish, not a scope.
- Probing questions — "Which numbers, compared between which systems, would make this experiment conclusive?"; "If the result held on only half the workload, would you still believe it?"

### Axis 2 — Baseline and control fairness

- State what is compared against what. The baseline must be real, reproducible and equally tuned — same data, same environment, same measurement pipeline on both sides.
- Single-variable principle — one meaningful difference per comparison arm; everything else pinned.
- Seeds, repeats and variance — equal run counts per arm; the seed list pinned in the config; error-bar semantics (std vs confidence interval, with n) decided before launch.
- Probing questions — "Is the baseline number produced by the same code path and harness as the candidate, or quoted from a paper?"; "Are the run counts equal across arms?"

### Axis 3 — Measurement accuracy

- Metric definitions pinned first — exact formula, unit, aggregation, and WHERE in the pipeline each metric is computed. A number without a pinned definition is unfalsifiable.
- Iteration counts and warmup — how many measured iterations, how many warmup iterations discarded, and why exactly those numbers.
- Timing hygiene — the timed region contains only the measured target, with setup, IO, logging, compilation and synchronization outside it. State what could leak in.
- Environment noise — known noise sources (contention, thermals, background jobs) declared and equalized across arms.
- Probing questions — "Does the timer bracket the kernel only, or does it also swallow the host-to-device copy?"; "Why 10 warmup iterations and not 2 or 50?"

### Axis 4 — Data completeness

- The summary ↔ detail chain — every exp-plan run's raw logs land in `content/runs/` (local-only), configs in `content/config/`, and every logical file or bundle is registered in `content_index.md`; per-run metadata (date, commit, seed, duration) is recorded alongside.
- Enough detail to re-derive the summary later — a later report (agentspace-better-exp-report) can only be as complete as what was captured now.
- Linked iterations — artifacts already owned by `iteration_NNNN/data/` stay there; the exp-plan references that single authoritative location instead of copying it.
- Probing questions — "If a number looks anomalous next week, which file tells you which seed and commit produced it?"; "Could someone else reconstruct the summary table from the files alone?"

### Axis 5 — Reproducibility and stopping

- Exact commands recorded in `progress.md` or `report.md`; tested key-repo commits recorded as `repo@sha` in the report evidence.
- Success and falsification criteria written BEFORE launch (Hypotheses and expectations); budget and abort conditions (runtime/cost ceiling, "stop when X").
- Pilot run — a tiny end-to-end run before the full budget burns (catches pipeline bugs, sizes the real runtime).
- Probing questions — "What result would make you abandon this direction entirely — and is that written down?"; "What is the largest run you can afford to lose to a crash?"

## 2. Output contract

Distill the confirmed answers into the `exp-plan` templates:

- `plan.md` Question / Scope / Hypotheses / Decision rules / Budget ← Axes 1 and 5; Experiment design ← Axes 2–3; every config file in `content/config/` gets a row in `content_index.md`.

Hand this confirmed design (as `exp-plan` section values and config rows) to the explicit plan-creation entry — the `agentspace-plan` skill (`/agentspace-plan`) — which creates, fills, starts and pins the package under its sole-entry rules. This skill never creates packages or invokes plan-creation scripts itself.

## 3. Boundaries

- This skill does not replace plan/iteration workflows — a measurement inside a plan's code change still happens inside iterations; exp records the experiment.
- Report and figure writing belongs to agentspace-better-exp-report.
- Nested experiment inside a research-plan: an `exp-plan` with a `Parent` in `plan/index.md` is driven and closed by its parent research envelope (`AGENTSPACE/rule/research.md`); confirm its hypothesis, metric definition and decision rules with the user once when setting up or briefing the research scope rather than interrupting the running envelope.
- If the user declines recording mid-alignment, stop the alignment. The experiment then proceeds unrecorded, and the offer is not repeated in the same session.
