---
description: "Create a dev-plan, exp-plan or research-plan via the sole plan entry."
argument-hint: "[--kind dev|exp|research] [goal and budget]"
skills: agentspace-plan
---

Use the `agentspace-plan` skill to create a plan package in the AGENTSPACE workspace of the current project root.

Follow the skill's plan-creation flow exactly: verify an existing AGENTSPACE workspace, confirm goal and kind (dev / exp / research) with the user when not already explicit, fill templates from rules, run `start-plan.sh` to pin `plan.md`, and initialize a budget envelope only with confirmed limits and approval. Never create plans automatically from other workflows.

$ARGUMENTS
