# Changelog-driven update rehearsal — v1.7.0

Date: 2026-11-25
Old ref: 59fee19 (workspace v1.6.1)
Changelog: versions/v1.7.0/CHANGELOG.md (3 change blocks, 1 8a-covered)
8a: PASS (scripts replaced from assets, templates/.gitignore verified)
8b: PASS — agent executed the text op in the kept sandbox per the changelog (1 edit in AGENTSPACE/AGENTS.md: the 并行工作区约定 line, built-in content replaced, target identified by the bullet title; on sandbox copies the same op was also exercised for a user-appended tail (kept verbatim), a hand-edited continuation (still replaced), a missing and a duplicated target line (skipped + reported, file untouched), and re-application (no-op)), then milestone-committed; doctor green; AGENTS.md byte-identical to the canonical asset (modulo HTML comments)
8c: PASS (version markers + architecture.json)
Convergence: PASS (scripts byte-identical, doctor green, status renders)
Result: PASS
