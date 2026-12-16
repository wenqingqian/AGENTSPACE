"""The graph object and its single-query operations."""

from .loader import load_graph


class Graph:
    """A directed, unweighted graph with a fixed node and edge set."""

    def __init__(self, nodes, edges):
        self._nodes = sorted(set(nodes))
        self._node_set = set(self._nodes)
        unique = []
        seen = set()
        for source, target in edges:
            edge = (source, target)
            if edge not in seen:
                seen.add(edge)
                unique.append(edge)
        self._edges = unique
        by_source = {}
        for source, target in unique:
            by_source.setdefault(source, []).append(target)
        self._by_source = by_source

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

    def _adjacency(self):
        return {
            source: sorted(targets)
            for source, targets in self._by_source.items()
        }

    def neighbors(self, node):
        self._require(node)
        return sorted(set(t for s, t in self._edges if s == node))

    def reachable(self, a, b):
        self._require(a)
        self._require(b)
        if a == b:
            return True
        adjacency = self._adjacency()
        seen = {a}
        queue = [a]
        while queue:
            node = queue.pop(0)
            for neighbor in adjacency.get(node, ()):
                if neighbor not in seen:
                    if neighbor == b:
                        return True
                    seen.add(neighbor)
                    queue.append(neighbor)
        return False

    def distance(self, a, b):
        self._require(a)
        self._require(b)
        if a == b:
            return 0
        adjacency = self._adjacency()
        seen = {a}
        frontier = [a]
        depth = 0
        while frontier:
            depth += 1
            following = []
            for node in frontier:
                for neighbor in adjacency.get(node, ()):
                    if neighbor not in seen:
                        if neighbor == b:
                            return depth
                        seen.add(neighbor)
                        following.append(neighbor)
            frontier = following
        return -1

    def run_batch(self, queries):
        from .batch import run_batch

        return run_batch(self, queries)
