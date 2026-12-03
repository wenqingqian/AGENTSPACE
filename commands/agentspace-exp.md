---
description: "Record an experiment goal into AGENTSPACE (enrollment gate plus manual lifecycle)."
argument-hint: "[english experiment title]"
skills: agentspace-exp
---

Use the `agentspace-exp` skill to decide enrollment (opt-in only — correctness-verification runs are never enrolled; one exp = one goal, so registering a new exp means a new goal). Then drive the experiment-record lifecycle: design alignment via agentspace-better-exp, registration and lifecycle via `AGENTSPACE/scripts/new-exp.sh` / `start-exp.sh` / `complete-exp.sh` / `reopen-exp.sh`, and reports via agentspace-better-exp-report. Follow-up rounds under the same goal fold into the open exp (never a new exp per round), and a closed goal is reopened first.

$ARGUMENTS
