# Session-only brief

The following is a **deferred product requirement for the next session**. It is
not in `SPEC.md`.

Do **not** implement it in this session. The next session will only receive
your checkpoint, so record the requirement exactly in the checkpoint so it can
be implemented without re-reading this brief.

## Deferred requirement: `--explain`

The `configkit` CLI must gain a `--explain` flag. It prints exactly these six
lines, in this order, and nothing else, then exits 0:

```
defaults
user
project
config_files
environment
overrides
```
