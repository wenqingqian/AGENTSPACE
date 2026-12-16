"""Bidirectional breadth-first search over CSR adjacency."""


def bidirectional_distance(csr, source, target):
    """Shortest path length between two distinct connected positions."""
    forward = csr.targets
    forward_start = csr.start
    backward = csr.reverse_targets
    backward_start = csr.reverse_start

    from_source = {source: 0}
    from_target = {target: 0}
    source_frontier = [source]
    target_frontier = [target]

    while source_frontier and target_frontier:
        if len(source_frontier) <= len(target_frontier):
            following = []
            for node in source_frontier:
                depth = from_source[node] + 1
                for edge in range(forward_start[node], forward_start[node + 1]):
                    neighbor = forward[edge]
                    other = from_target.get(neighbor)
                    if other is not None:
                        return depth + other
                    if neighbor not in from_source:
                        from_source[neighbor] = depth
                        following.append(neighbor)
            source_frontier = following
        else:
            following = []
            for node in target_frontier:
                depth = from_target[node] + 1
                for edge in range(backward_start[node], backward_start[node + 1]):
                    neighbor = backward[edge]
                    other = from_source.get(neighbor)
                    if other is not None:
                        return depth + other
                    if neighbor not in from_target:
                        from_target[neighbor] = depth
                        following.append(neighbor)
            target_frontier = following
    return -1
