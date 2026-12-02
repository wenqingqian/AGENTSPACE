# exp_{{ID}} {{TITLE}}

> Status: todo
> Created: {{DATE}}
> Index: see exp.md and exp/index.md (maintained by scripts/)
> Configs: exp/exp_spec/exp_{{ID}}/ (pre-created by new-exp.sh)
> Data: exp/exp_data/exp_{{ID}}/ (full experiment record, local-only, never committed)

## Question and scope

<!-- The question to answer (one sentence) + the fixed test scope (data/model/environment boundaries); state explicitly what is out of scope.
     One exp = a group of experiment rounds under one big goal: this section holds the goal-level question and scope; per-round detail stays in the "Rounds" section.
     Do not start running before the scope is fixed (the agentspace-better-exp alignment output lands in this section). -->

## Hypotheses and expectations

<!-- Goal-level expected result + success criteria + falsification criteria (written before the first run); stop conditions and budget (time/cost ceiling). -->

## Design and configs

<!-- Goal-level method summary: baseline and control (fairness: same data / same environment / same protocol, single variable) / number of iterations and warmup /
     timing protocol (only the core goal, no external overhead) / random seeds and variance reporting / metric definitions (formula/unit/statistical protocol) /
     reproduction commands. Config files go into exp/exp_spec/exp_{{ID}}/ and are registered one by one (file name + one-sentence description;
     name them per round when there are several, e.g. run1-baseline.yaml, run2-lr-sweep.yaml). -->

## Rounds

<!-- One exp = one big goal: later small rounds (new parameter round / re-measurement / incremental result) append to this section without opening a new exp,
     and need no second enrollment confirmation (telling the agent is enough); when the attribution is unclear (follow-up round or new goal), ask the user.
     One level-3 heading per round, appended in time order, historical rounds never modified
     except a correction line when the discovery rule fixes a factual error:
       ### run-1 ({{DATE}}) — one sentence for this round's question
       - change: what changed relative to the previous round (single variable); the first round states the main settings
       - config: this round's config file name (inside exp/exp_spec/exp_{{ID}}/)
       - result: one sentence for this round's conclusion
       - data: this round's artifacts under exp/exp_data/exp_{{ID}}/ (a per-round subdirectory run1/ is recommended)
     The goal-level five-axis design alignment is done once at enrollment; later rounds do an incremental check (what changed, still single-variable). -->

## Links

<!-- Linked plan / iteration (optional); the key repo commit points used for the test land in the index at close via --commit. -->

## Report summary

<!-- Optional: the tracked executive summary of the experiment report (conclusion first,
     key numbers, data paths). The full report stays in exp_data/exp_{{ID}}/report.md
     (local-only); this section is what survives git/audit/migration. -->

## Result

<!-- one-line conclusion; required before closing the exp -->

## Data artifacts

<!-- What each file under exp_data/exp_{{ID}}/ is and how it was produced (per round when there are several).
     exp_data is the local-only full record (never committed); copy the linked iteration's data/ artifacts here;
     durable conclusions go into this section and into notes, never relying on exp_data's transferability. -->

## Log

<!-- append-only: append one line per work session, never modify historical lines.
     A factual error is corrected in place and recorded with a correction line
     under the three-tier discovery rule. -->
- {{DATE}} created
