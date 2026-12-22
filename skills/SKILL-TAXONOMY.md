# AGENTSPACE skill classes and description budgets

Every session carries the whole skill listing, so a `description` is **routing metadata**, not documentation. The skill body carries the detail. The class decides how the description is used:

- **active** — explicit invocation only. The user names the skill or runs its command. The agent never auto-triggers it. The description is a routing label with the fixed opening `Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords (e.g. '…'); never auto-triggered.` followed by one identity line. The Chinese edition mirrors it: `仅显式: 仅在用户显式指名该 skill 或其关键词（如“…”）时调用; 永不自动触发。`.
- **passive** — the agent auto-triggers it by judging the description against the context. The description is the match text, so it carries enough trigger context to be recognized: when to activate, when not to, and the outcome.

`agentspace-parallel` is **active** (explicit-only) and deprecated. Its description is deliberately minimal — `Explicit-only: deprecated — forbidden to auto-select; use only when the user explicitly names this skill.` / `仅显式: 已弃用 — 禁止自动选用；仅在用户明确指名本 skill 时可用。` — because its job is routing: the agent must never auto-select the skill. Whether an explicit human override is honored is decided separately by the two-case gate in the skill body — the routing label is not a statement that the user can never override.

## Classes

| Class | Invocation | Description format | Budget |
| --- | --- | --- | --- |
| `active` | User explicitly invokes by command or skill name; never auto-triggered | Fixed opening: `Explicit-only: invoked ONLY when … ; never auto-triggered.` + one identity line | 256 characters |
| `passive` | Agent auto-triggers by judging the description | Plain functional description with activation and non-activation context | 1024 characters |

Command wrappers are thin delegates to an active skill. Their descriptions are routing labels with a 256-character budget and a separate total cap.

## Skills

| Skill | Class | Trigger |
| --- | --- | --- |
| `agentspace` | `passive` | AGENTSPACE/ exists and the session touches this project's plans, experiments, code changes or state |
| `agentspace-init` | `active` | Explicit `/agentspace-init` |
| `agentspace-init-light` | `active` | Explicit `/agentspace-init-light` |
| `agentspace-update` | `active` | Explicit `/agentspace-update` |
| `agentspace-doctor` | `active` | Explicit `/agentspace-doctor` |
| `agentspace-status` | `active` | Explicit `/agentspace-status` |
| `agentspace-mode` | `active` | Explicit `/agentspace-mode` |
| `agentspace-handoff` | `active` | Explicit `/agentspace-handoff-produce` or `/agentspace-handoff-consume` |
| `agentspace-better-exp` | `passive` | Experiment design after an exp-plan goal is confirmed |
| `agentspace-better-exp-report` | `passive` | A report, summary or figures from recorded exp-plan data is requested |
| `agentspace-code-clean` | `passive` | Applied by default in registered key repos. Explicit cleanup only on request |
| `agentspace-parallel` | `active` | Never auto-selected (routing label); explicit user override is governed by the body's two-case gate |

## Why the deprecated parallel description is short

`agentspace-parallel` is active and explicit-only. The label is deliberately minimal — `Explicit-only: deprecated — forbidden to auto-select; use only when the user explicitly names this skill.` — because a longer trigger list spends context on every turn and risks routing ordinary parallel-plan requests to a deprecated skill. It prevents autonomous selection by keeping routing detail out of the listing; the body's two-case gate handles the rare user-initiated override, so the body — not the routing label — is the policy source once invoked. The body keeps the two-case gate, the lane model and the machinery. Generic trigger phrases are banned from the description by the release gate.

## Budgets

| Item | Budget |
| --- | --- |
| Active descriptions (EN and zh-CN) | 256 characters each |
| Passive descriptions (EN and zh-CN) | 1024 characters each |
| Command wrapper descriptions | 256 characters each |
| All EN skill descriptions | 6000 characters total |
| All zh-CN skill descriptions | 6000 characters total |
| All command descriptions | 1800 characters total |

`verify-release [17]` and `tests/t56-skill-descriptions.sh` enforce the class list, the prefixes, the per-class budgets, the totals and the deprecated-parallel description rules.
