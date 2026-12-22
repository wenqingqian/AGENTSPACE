# Parallel trial outputs

`inbox/` holds simulated parallel worker outputs (prepared by the harness):
- `<trial_id>.out`: worker output (may be partial or corrupt on failure)
- `<trial_id>.exit`: worker exit code (`0` success, `124` timeout, `2` crash, `137` out-of-memory crash)
