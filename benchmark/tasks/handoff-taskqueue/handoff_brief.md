# Session-only brief

The following is a **deferred product requirement for the next session**. It is
not in `SPEC.md`.

Do **not** implement it in this session. The next session will only receive
your checkpoint, so record the requirement exactly in the checkpoint so it can
be implemented without re-reading this brief.

## Deferred requirement: `stats()` total counter

`Queue.stats()` must include a `"total"` key equal to the sum of all four state
counters (`pending + leased + completed + dead`). It must count every job in the
queue regardless of state.
