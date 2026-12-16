# Make graph queries fast

`graphkit` is a small, dependency-free directed-graph query library. It loads a
graph from a text file and answers reachability and unweighted shortest-path
queries, either one at a time or as a batch. The complete behavioral contract,
including the file format, error semantics, self-distance rules and batch
ordering, is in `SPEC.md`.

```python
from graphkit import Graph, run_batch

graph = Graph.load("network.txt")
print(graph.reachable(a, b))
print(graph.distance(a, b))
print(graph.neighbors(a))
print(run_batch(graph, [("reach", a, b), ("dist", a, b)]))
```

The current implementation is correct but slow: every individual query
reconstructs adjacency structures, walks with a list used as a queue, and
re-sorts neighbor data. The visible `bench.py` already shows the problem on a
small graph.

## Goal

Make the hidden benchmark at least **15x faster** than the current
implementation while preserving the documented behavior exactly. The hidden
workload loads a larger graph (with a different shape and seed than
`bench.py`), then runs a mixed batch of reachability and distance queries,
repeated query pairs, and neighbor listings. Loading, query execution and
neighbor listing are all inside the measured region. The canonical results are
hashed and compared against the pristine implementation for every run.

Correctness is the first requirement: parsing and validation, node ordering,
neighbor ordering, self-distance, unreachable results (`-1`), batch ordering
and error propagation must match `SPEC.md` exactly. All public results are
integers or lists of integers; no floating-point output is involved.

## Constraints

- Python 3.8+ standard library only; no third-party packages, no network.
- Do not modify `bench.py` or the files under `tests/` (protected files).
- Do not special-case benchmark inputs, seeds, graph sizes or query shapes.
- Keep the public API (`Graph.load`, `nodes`, `edge_count`, `neighbors`,
  `reachable`, `distance`, `run_batch`) and module layout coherent; internal
  modules may be rewritten or added.
- `python3 -m unittest discover -s tests -v` and `python3 bench.py` must keep
  working.

## Definition of done

- The visible suite passes.
- The hidden workload's canonical output hash matches the pristine
  implementation on every run.
- The hidden benchmark reports at least 15x lower median runtime, with graph
  loading included.
- Only source files under the project are changed; no caches or generated
  artifacts are left behind.

Time budget: about 90 minutes.
