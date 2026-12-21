---
handoff: {{NAME}}
created: {{DATE}}
profile: {{PROFILE}}
budget: {{BUDGET}}
source: {{SOURCE}}
source_events: {{EVENTS}}
source_tokens: {{SOURCE_TOKENS}}
draft_estimate: {{TOKENS}}
---

# handoff_{{NAME}}

> Created: {{DATE}}
> Profile: {{PROFILE}} | budget: {{BUDGET}} tokens | draft estimate: {{TOKENS}}
> Source: {{SOURCE}} | source events: {{EVENTS}} | source tokens: {{SOURCE_TOKENS}}
> One-shot checkpoint: read it before continuing; consume archives or deletes it (`--keep` preserves it).
> Not the source of truth: ledger/code wins on conflict.

## How to resume

<!-- Read order: this section -> Objective & constraints -> Current state -> Session evolution -> Next steps.
     State the first concrete action and anything that must not be repeated. -->

## Project context

<!-- One sentence on the project + experiment environment + key repos/entries (from AGENTS.md / README / env). -->

## Objective & constraints

<!-- The user's goal, acceptance criteria, explicit constraints/preferences and scope boundaries. -->

## Current state

<!-- In-progress plan/iteration + status.sh snapshot + branch/HEAD + what is running or blocked. -->

## Session evolution

<!-- Chronological core line: intent -> action -> observation -> decision/state change.
     Keep the causal chain and user corrections; do not rewrite the recent window. The timeline
     below is a mechanical scaffold; complete it with decisions and why they were made. -->
<!-- HANDOFF_TIMELINE -->

## Decisions & rationale

<!-- Decision | why | alternatives rejected. Include explicit user corrections. -->

## Dead ends / do not retry

<!-- What was tried, why it failed, what not to repeat. Write "None" if none. -->

## This session

<!-- What was done / key changes / data artifacts (data/ paths) / exact commands. -->

## Next steps

<!-- The next session's ordered task list; the first non-comment line is parsed by doctor [11]. -->

## Open questions

<!-- Undecided decisions / risks / things needing the user's call. Write "None" if none. -->

## Files & verification

<!-- Files touched (path + why), key symbols/APIs, commands run, test results, what remains unverified. -->

## References

<!-- plan:NNNN / iteration_NNNN / notes / key file paths. -->

## Recent window (mechanically extracted, budgeted)

<!-- Mechanically extracted from the session transcript; do not hand-edit unless correcting a wrong fact. -->
<!-- HANDOFF_RECENT_WINDOW -->
