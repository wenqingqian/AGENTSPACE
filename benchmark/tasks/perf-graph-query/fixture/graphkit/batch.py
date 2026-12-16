"""Batched query execution."""


def run_batch(graph, queries):
    """Evaluate (kind, a, b) queries and return their integer results."""
    results = []
    for query in queries:
        fields = tuple(query)
        if len(fields) != 3:
            raise ValueError("query must be (kind, a, b)")
        kind, a, b = fields
        if kind == "reach":
            results.append(1 if graph.reachable(a, b) else 0)
        elif kind == "dist":
            results.append(graph.distance(a, b))
        else:
            raise ValueError("unknown query kind: %r" % (kind,))
    return results
