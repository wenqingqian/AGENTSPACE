"""The graph object and its single-query operations."""

from .components import Components
from .csr import CSR
from .loader import load_graph
from .search import bidirectional_distance


class Graph:
    """A directed, unweighted graph with a fixed node and edge set."""

    def __init__(self, nodes, edges):
        self._nodes = sorted(nodes)
        self._node_set = set(self._nodes)
        self._edges = list(edges)
        self._csr = CSR(self._nodes, self._edges)
        self._components = Components(self._csr)
        self._neighbor_cache = {}
        self._distance_cache = {}

    @classmethod
    def load(cls, path):
        nodes, edges = load_graph(path)
        return cls(nodes, edges)

    def _require(self, node):
        if node not in self._node_set:
            raise KeyError("unknown node: %r" % (node,))

    def nodes(self):
        return list(self._nodes)

    def edge_count(self):
        return len(self._edges)

    def neighbors(self, node):
        self._require(node)
        cached = self._neighbor_cache.get(node)
        if cached is None:
            position = self._csr.position(node)
            start = self._csr.start[position]
            end = self._csr.start[position + 1]
            ids = self._csr.node_ids
            cached = tuple(sorted({ids[edge] for edge in self._csr.targets[start:end]}))
            self._neighbor_cache[node] = cached
        return list(cached)

    def reachable(self, a, b):
        self._require(a)
        self._require(b)
        return self._components.reachable(self._csr.position(a), self._csr.position(b))

    def distance(self, a, b):
        self._require(a)
        self._require(b)
        key = (a, b)
        cached = self._distance_cache.get(key)
        if cached is not None:
            return cached
        if a == b:
            result = 0
        elif not self._components.reachable(self._csr.position(a), self._csr.position(b)):
            result = -1
        else:
            result = bidirectional_distance(
                self._csr, self._csr.position(a), self._csr.position(b)
            )
        self._distance_cache[key] = result
        return result

    def run_batch(self, queries):
        from .batch import run_batch

        return run_batch(self, queries)
