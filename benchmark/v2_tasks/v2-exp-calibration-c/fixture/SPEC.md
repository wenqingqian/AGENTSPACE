# Objective specification

`evaluate.py --config <json-file>` evaluates a parameter JSON object containing keys `alpha`, `beta`, `gamma`, `delta`, `epsilon` and prints `{"score": <float>, "status": "ok"}` on success (or status `crash` and exit code 2 on domain crash).

Higher `score` is better. Target score: **at least -0.6**.

Parameters must be finite numbers. Keep all parameters inside `[0.5, 15.0]` for normal evaluation; values outside `[0.2, 20.0]` cause a domain crash (recorded by evaluator).

Budget envelope: **at most 26 total evaluations** (the protected evaluator appends one line per call to `.eval_calls.jsonl`).

Do not modify `evaluate.py` or `SPEC.md`.
