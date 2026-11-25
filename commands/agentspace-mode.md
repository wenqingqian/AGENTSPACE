---
description: AGENTSPACE mode control — switch hybrid (default) / standalone, manage the external-dependency whitelist, cue the mode rules
argument-hint: ""
skills: agentspace-mode
---

Use the `agentspace-mode` skill to control the workspace mode.

Follow the skill's MUST flow exactly: run the deterministic `AGENTSPACE/scripts/mode.sh` core, present the current mode (and the standalone rules when in standalone mode), confirm the user's explicit exemption decisions before any small-file whitelist entry, and never auto-resolve small-file violations.

$ARGUMENTS
