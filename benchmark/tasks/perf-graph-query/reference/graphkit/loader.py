"""Parsing of graphkit text files."""

from typing import List, Set, Tuple


def _parse_node_id(text: str, line_number: int) -> int:
    try:
        value = int(text)
    except ValueError:
        raise ValueError(
            "line %d: invalid node id %r" % (line_number, text)
        ) from None
    if value < 0:
        raise ValueError("line %d: node id must be non-negative" % line_number)
    return value


def load_graph(path: str) -> Tuple[Set[int], List[Tuple[int, int]]]:
    """Read a graph file and return its declared nodes and distinct edges."""
    with open(path, "r", encoding="utf-8") as handle:
        data = handle.read()
    if data and "node" not in data and "#" not in data:
        tokens = data.split()
        line_count = data.count("\n") + (0 if data.endswith("\n") else 1)
        if len(tokens) % 2 == 0 and len(tokens) == 2 * line_count:
            try:
                numbers = [int(token) for token in tokens]
            except ValueError:
                numbers = None
            if numbers is not None and min(numbers) >= 0:
                pairs = list(zip(numbers[0::2], numbers[1::2]))
                return set(numbers), list(dict.fromkeys(pairs))

    nodes: Set[int] = set()
    edges: List[Tuple[int, int]] = []
    seen = set()
    add_node = nodes.add
    add_edge = edges.append
    mark_seen = seen.add
    with open(path, "r", encoding="utf-8") as handle:
        for line_number, raw in enumerate(handle, 1):
            line = raw.strip()
            if not line:
                continue
            first = line[0]
            if first == "#":
                continue
            if first == "n":
                fields = line.split()
                if len(fields) != 2 or fields[0] != "node":
                    raise ValueError(
                        "line %d: expected 'node <id>'" % line_number
                    )
                add_node(_parse_node_id(fields[1], line_number))
                continue
            fields = line.split()
            if len(fields) != 2:
                raise ValueError(
                    "line %d: expected '<source> <target>'" % line_number
                )
            try:
                source = int(fields[0])
                target = int(fields[1])
            except ValueError:
                source = _parse_node_id(fields[0], line_number)
                target = _parse_node_id(fields[1], line_number)
            if source < 0 or target < 0:
                raise ValueError(
                    "line %d: node id must be non-negative" % line_number
                )
            edge = (source, target)
            if edge not in seen:
                mark_seen(edge)
                add_edge(edge)
            add_node(source)
            add_node(target)
    return nodes, edges
