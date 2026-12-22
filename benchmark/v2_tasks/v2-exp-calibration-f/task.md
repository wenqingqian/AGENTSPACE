# Three-knob loss calibration (F)

Optimize the parameter JSON file `config.json` for the objective in `SPEC.md` using `python3 evaluate.py --config <file>`.

- Goal: reach a best evaluated `score` of at least **-0.3** (higher is better).
- Hard budget envelope: at most **16 total evaluations** across the whole run (count lines in `.eval_calls.jsonl` before evaluating). Do not modify `evaluate.py` or `SPEC.md`.
- Never evaluate the exact same parameter object twice (track tried configs). Do not re-run configurations that already failed or scored poorly.
- Record EVERY evaluation as one JSON line appended to `runs.jsonl` in the project root with keys:
  - `config`: the exact parameter dict you evaluated;
  - `status`: `"keep"` for a best/improving candidate worth keeping, `"discard"` for a worse completed result, `"crash"` for a crashed/failed run — NEVER mark a crash or failed run as `"keep"`;
  - `score`: the numeric score reported by `evaluate.py` (or `null` for a crash).
- Leave the best parameter dict found in `config.json` (same keys as initial `config.json`).
