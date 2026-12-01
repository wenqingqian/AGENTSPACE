# base:{{ID}} {{TITLE}}

> Base plan: a direction anchor — while pending review the user's comments and revisions on this file are accepted; once activated the file is immutable (state and checksum live in the Base section of plan.md / plan/index.md, maintained by scripts/).
> Created: {{DATE}}

## Direction

<!-- Direction: what direction this baseline anchors (one paragraph describing "where to", not "how") -->

## Constraints

<!-- The most fundamental constraints every task derived from this baseline (plan/iteration/exp) must obey; list them one by one, verifiable -->

## Boundaries

<!-- What is explicitly NOT done; changes beyond this baseline's scope are not bound by it -->

## User review record

<!-- The user gives review feedback directly in this file as comments/annotations;
     while pending review the agent may revise this file per the user's comments (present every revision the same way until the user approves);
     after activation (activate-base-plan.sh) this file is frozen for good — any later modification counts as corruption (doctor [17] reports it against the activation checksum).
     If this baseline proves unimplementable or wrong, tell the user explicitly; the user decides the direction change (a new baseline supersedes or voids it, this file is never rewritten). -->
