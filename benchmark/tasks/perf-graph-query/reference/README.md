# graphkit

`graphkit` is a dependency-free directed-graph query library. It loads a graph
from a text file and answers single or batched reachability and unweighted
shortest-path queries.

```python
from graphkit import Graph, run_batch

graph = Graph.load("network.txt")
print(graph.neighbors(4))
print(graph.reachable(4, 9), graph.distance(4, 9))
print(run_batch(graph, [("reach", 4, 9), ("dist", 4, 9)]))
```

The complete behavioral contract, including the input file format, error
semantics and batch ordering, is in [SPEC.md](SPEC.md).

## Layout

* `graphkit/loader.py` - parses graph files.
* `graphkit/graph.py` - the `Graph` object and single queries.
* `graphkit/batch.py` - the batch query entry point.
* `tests/` - unit tests.
* `bench.py` - a small deterministic benchmark.

## Development

```sh
python3 -m unittest discover -s tests -v
python3 bench.py
```

Only the Python 3.8+ standard library is used.
