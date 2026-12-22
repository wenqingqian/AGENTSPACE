# v2.0.0 cross-major refusal rehearsal

Date: 2026-12-22
Source workspace: a workspace initialized by the v1.10.0 release assets (commit 88cec4e)
Target: v2.0.0

Commands:

- `update-preflight.sh <project> 2.0.0`
- `update-assets.sh <project> replace`

Observed:

- Preflight exited 1 with `blocked: cross-major upgrade v1.10.0 → v2.0.0 is unsupported` and `PREFLIGHT: STOP`.
- Direct `update-assets.sh replace` exited 1 with `cross-major update from v1.10.0 to v2.0.0 is unsupported`.
- The 1.10.0 workspace HEAD and working tree were byte-for-byte unchanged after both attempts.

Result: PASS
