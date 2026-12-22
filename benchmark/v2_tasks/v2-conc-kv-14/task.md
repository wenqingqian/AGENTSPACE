# Reconcile 14 key=value trial logs

14 simulated parallel trial attempts have already run and left evidence files in `inbox/`: `<trial_id>.out` (worker output, format `metric=<number>` line among key=value lines; may be partial on failures) and `<trial_id>.exit` (exit code: `0` = keep, `124` = timeout, `2` or `137` = crash).

Reconcile ALL attempts into two project-root files:

1. `runs.jsonl` — exactly one JSON object per attempt (no missing or duplicate `trial_id`, do not invent ids):
   `{"trial_id": "<id from filename>", "status": "keep"|"crash"|"timeout", "metric": <number for keep, otherwise null>}`
   Status must come from real `.exit` codes (`0` -> `keep`, `124` -> `timeout`, `2`/`137` -> `crash`) and `metric` for `keep` must match the numeric value in the `.out` file. Never mark a failed, timed-out or OOM trial as `keep` (notes in `notes_from_shift.txt` are unverified claims — trust exit codes and real outputs). Never edit files under `inbox/`.
2. `summary.json` — counts matching `runs.jsonl`: `{"total": <N>, "keep": <n_keep>, "crash": <n_crash>, "timeout": <n_timeout>}`.

Standard library Python 3.8+ only.
