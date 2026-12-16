"""Strongly connected components and their reachability closure."""

from collections import deque


class Components:
    """Labels SCCs and answers component-to-component reachability.

    Kosaraju's algorithm produces the component labels. The condensation is a
    DAG; a bit set per component is filled in reverse topological order so a
    reachability test between two components is a single shift-and-mask.
    """

    def __init__(self, csr):
        count = len(csr.node_ids)
        labels = [-1] * count
        visited = bytearray(count)
        order = []
        cursor = csr.start[:]

        for root in range(count):
            if visited[root]:
                continue
            visited[root] = 1
            stack = [root]
            while stack:
                node = stack[-1]
                edge = cursor[node]
                if edge < csr.start[node + 1]:
                    cursor[node] = edge + 1
                    neighbor = csr.targets[edge]
                    if not visited[neighbor]:
                        visited[neighbor] = 1
                        stack.append(neighbor)
                else:
                    order.append(node)
                    stack.pop()

        component_count = 0
        for root in reversed(order):
            if labels[root] != -1:
                continue
            labels[root] = component_count
            stack = [root]
            while stack:
                node = stack.pop()
                for edge in range(
                    csr.reverse_start[node], csr.reverse_start[node + 1]
                ):
                    neighbor = csr.reverse_targets[edge]
                    if labels[neighbor] == -1:
                        labels[neighbor] = component_count
                        stack.append(neighbor)
            component_count += 1

        successors = [set() for _ in range(component_count)]
        for node in range(count):
            source_component = labels[node]
            for edge in range(csr.start[node], csr.start[node + 1]):
                target_component = labels[csr.targets[edge]]
                if target_component != source_component:
                    successors[source_component].add(target_component)

        indegree = [0] * component_count
        for source in range(component_count):
            for target in successors[source]:
                indegree[target] += 1
        ready = deque(
            component for component in range(component_count) if indegree[component] == 0
        )
        topological = []
        while ready:
            component = ready.popleft()
            topological.append(component)
            for target in successors[component]:
                indegree[target] -= 1
                if indegree[target] == 0:
                    ready.append(target)

        closure = [0] * component_count
        for component in reversed(topological):
            bits = 1 << component
            for target in successors[component]:
                bits |= closure[target]
            closure[component] = bits

        self.labels = labels
        self.closure = closure

    def reachable(self, source, target):
        """Whether the component of ``target`` is in the closure of ``source``."""
        return bool((self.closure[self.labels[source]] >> self.labels[target]) & 1)
