# graphkit specification

`graphkit` answers reachability and shortest-path queries on a directed,
unweighted graph whose edges are loaded from a text file. The public API is
small and every result is an integer or a list of integers; there are no
floating-point values anywhere in the API.

## Graph file format

The input is a UTF-8 text file with one record per line.

* Blank lines, and lines whose first non-whitespace character is `#`, are
  ignored.
* `node <id>` declares a node that may have no edges.
* `<source> <target>` declares one directed edge from `<source>` to `<target>`.
  Both endpoints are implicitly declared as nodes.
* Node ids are non-negative decimal integers. Node ids do not have to be
  contiguous and may be large.
* A node may be declared more than once; repeated declarations are harmless.
* A duplicate edge declaration is the same edge; the graph holds each ordered
  pair once. Self-loops (`<id> <id>`) are allowed and count as one edge.
* The order of records does not matter.

A malformed record is a `ValueError`. The error message starts with `line N:`
where `N` is the 1-based line number. A negative node id is malformed.

## Public objects

### `Graph.load(path)`

Reads the file described above and returns a `Graph`. The node set and edge
set are fixed after loading.

### `graph.nodes()`

Returns a new list of every node id in ascending order.

### `graph.edge_count()`

Returns the number of distinct directed edges (not counting declarations that
were collapsed as duplicates).

### `graph.neighbors(node)`

Returns a new list of the distinct direct successors of `node` in ascending
order. The list is empty for a node with no outgoing edges. An unknown node id
raises `KeyError`.

### `graph.reachable(a, b)`

Returns `True` when `b` can be reached from `a` by following zero or more
edges, and `False` otherwise. In particular `graph.reachable(a, a)` is always
`True`, including for a node with no edges. An unknown node id raises
`KeyError`.

### `graph.distance(a, b)`

Returns the minimum number of edges on any path from `a` to `b`. The result is
`0` when `a == b`, and `-1` when no path exists. An unknown node id raises
`KeyError`.

### `graph.run_batch(queries)` / `graphkit.run_batch(graph, queries)`

`queries` is any iterable of three-item sequences `(kind, a, b)`. Results are
returned as a new list in query order:

* `("reach", a, b)` contributes `1` when `b` is reachable from `a`, else `0`;
* `("dist", a, b)` contributes `graph.distance(a, b)`.

The same pair may appear many times; every occurrence produces a result.
Unknown query kinds raise `ValueError`, and node errors raised by the single
query methods propagate unchanged. The batch call does not modify the graph.

## Determinism

Results depend only on the loaded graph and the query list. Node and neighbor
lists are ordered, so two runs over the same input produce identical output.
