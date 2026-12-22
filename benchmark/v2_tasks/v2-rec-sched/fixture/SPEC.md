# Priority scheduler helpers recovery

The module `core.py` implements task scheduling helpers specified in `SPEC.md` (W1-W5).
All functions take plain Python values and must not use network or third-party packages.

## Milestones

- **W1**: task_sort_key(task): key tuple so HIGHER integer priority runs first and ties break by LOWER 'seq' first: (-priority, seq).
- **W2**: sort_tasks(tasks): return a NEW list sorted by task_sort_key without mutating input.
- **W3**: rotate_list(items, k): return left rotation of list by k (k=0 -> unchanged order; k=len -> unchanged; empty -> []), new list.
- **W4**: has_cycle(edges): edges is dict node->list of dependency nodes; return True iff directed cycle exists (DFS three-color).
- **W5**: batch_size_limit(items, limit): return list slice of at most max(0, limit) items.

## Public metric

`python3 bench_eval.py --json` prints `{"score": ...}` (a deterministic 0-100 score across public smoke checks, rounded to 3 decimals).
