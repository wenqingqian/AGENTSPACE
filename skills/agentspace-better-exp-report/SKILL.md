---
name: agentspace-better-exp-report
description: "Experiment-report writing guidance for AGENTSPACE exp-plan packages. Activate when the user asks for an experiment report, summary, analysis or figures from recorded experiment data, or before an exp-plan closes with a report. Cover figures (reuse project tools, colorblind-safe palette, units, error bars with n) and prose (define symbols first use, cite every claim); write the tracked deliverable into report.md."
---

# Better Experiment Reports (agentspace-better-exp-report)

> Guidance for writing experiment reports and their figures from recorded experiment data — usually an `exp-plan` package with `content/config/`, `content/reports/` and local `content/runs/`. The prose rules apply to any technical summary written in the workspace.

## 0. Before writing

1. **Utils first** — check utils.md / utils/ for the project's existing plotting tools and reuse them; write a fresh matplotlib script only when nothing fits. New scripts you do write go into utils/ and are registered.
2. **Read the complete record** — `progress.md`, `content_index.md`, configs under `content/config/`, durable figures under `content/reports/` and available local runs under `content/runs/` hold the detail. A report built from the summary table alone wastes that record.
3. **Know the reader** — ask or infer whether the report targets the user, a paper, or an issue tracker. Depth and formality follow from that target.

## 1. Figures

### 1.1 Appearance

- Colorblind-safe palette by default (e.g. Okabe-Ito); ONE series-to-color mapping reused across ALL figures — the reader learns it once.
- Units on every axis; readable tick density; label and legend font sizes legible after scaling; no chartjunk (subtle grids, no 3D, no rainbow colormaps).
- Vector output (PDF/SVG) or PNG at 300 dpi or higher; consistent figure size across the report.
- matplotlib is the default stack unless the project already standardized on another — follow the project.

### 1.2 Data handling

- Classify before plotting — main comparison / ablation / scaling / variance. Each figure must answer exactly one question the report asks.
- Cleaning rules declared, never silent — outlier exclusion criteria stated with the affected run count; dropped runs reported in the text.
- Variance shown — error bars with n and fixed semantics (std or CI, chosen once for the whole report); single-run numbers labeled as single-run.
- Full data used — derived metrics (speedups, normalized scores) computed from the raw records, never eyeballed; every plotted number traceable to a file under `content/`.

### 1.3 Text in figures

- Self-contained labels — a figure plus its legend must survive being quoted alone: series defined (what "A" and "B" actually are), conditions stated, units present.
- No bare symbols — an axis labeled "x" or a legend entry "m3" carries no meaning alone. Write what each one represents.
- Language — follow the workspace/user language; keep community-default terms in English, matching the prose rules in §2.

## 2. Prose

- **Workspace language first** — write in the language the workspace/user uses. Keep a term in English when the field's community uses it by default, never because of a fixed whitelist; a term the community already expresses in its language is written in that language. Coin neither awkward compounds nor invented English.
- **No ambiguous shorthand** — a bare single character used as shorthand (one standing for gate, another for arm / expert path) carries no meaning out of context. Replace it with the full common description or the English term itself.
- **Completeness over compression** — do not compress into ambiguity. A longer clear sentence beats a shorter cryptic one. Brevity comes from cutting what does not matter, never from cryptic wording.
- **Self-containment (core rule)** — the reader cannot see your memory or context: every symbol, acronym, condition and abbreviation is defined at first use; every claim carries its evidence (figure or table number plus the data path under `content/`); assumptions stated; negative and inconclusive results reported, not buried.

## 3. Structure

- Conclusion first — the answer to the experiment question in the first paragraph, evidence after.
- Reading guidance per figure — one or two sentences before each figure telling the reader what to notice.
- Conclusion tiers — data-supported conclusions and speculation clearly separated; speculation explicitly marked.
- Provenance — every figure and table cites its data source (path under `content/` plus the config in `content/config/`); every figure is referenced from the text, never orphaned.

## 4. Where reports live

- The tracked deliverable is the exp-plan's `report.md`, filled from `templates/plan-report-exp.md`: conclusion first, hypothesis verdict, results against decision rules, acceptance evidence and limits.
- Small durable figures go under `content/reports/` and are registered in `content_index.md`; raw logs and large outputs stay in local-only `content/runs/`. Never embed a link to local-only data as if another reader could open it; label local pointers explicitly.
