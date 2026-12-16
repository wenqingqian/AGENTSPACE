"""Compressed sparse row storage for a fixed directed graph."""


class CSR:
    """Forward and reverse adjacency in flat arrays.

    Nodes are addressed by their position in ``node_ids``. Target values and
    source values are positions as well, so traversals never touch the mapping
    table once the structure is built.
    """

    def __init__(self, node_ids, edges):
        self.node_ids = list(node_ids)
        count = len(self.node_ids)
        dense = count > 0 and self.node_ids[0] == 0 and self.node_ids[-1] == count - 1
        self._dense = dense
        if dense:
            self.index = None
            pairs = edges
        else:
            index = {
                node: position for position, node in enumerate(self.node_ids)
            }
            self.index = index
            pairs = [(index[source], index[target]) for source, target in edges]

        start = [0] * (count + 1)
        reverse_start = [0] * (count + 1)
        for source, target in pairs:
            start[source + 1] += 1
            reverse_start[target + 1] += 1
        for position in range(count):
            start[position + 1] += start[position]
            reverse_start[position + 1] += reverse_start[position]

        targets = [0] * len(edges)
        reverse_targets = [0] * len(edges)
        source_cursor = start[:]
        target_cursor = reverse_start[:]
        for source, target in pairs:
            targets[source_cursor[source]] = target
            source_cursor[source] += 1
            reverse_targets[target_cursor[target]] = source
            target_cursor[target] += 1

        self.start = start
        self.targets = targets
        self.reverse_start = reverse_start
        self.reverse_targets = reverse_targets

    def position(self, node):
        """Return the dense position of ``node``."""
        if self._dense:
            return node
        return self.index[node]
