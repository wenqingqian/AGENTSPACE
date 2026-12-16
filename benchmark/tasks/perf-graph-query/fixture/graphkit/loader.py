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
    nodes: Set[int] = set()
    edges: List[Tuple[int, int]] = []
    seen = set()
    with open(path, "r", encoding="utf-8") as handle:
        for line_number, raw in enumerate(handle, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            fields = line.split()
            if fields[0] == "node":
                if len(fields) != 2:
                    raise ValueError(
                        "line %d: expected 'node <id>'" % line_number
                    )
                nodes.add(_parse_node_id(fields[1], line_number))
                continue
            if len(fields) != 2:
                raise ValueError(
                    "line %d: expected '<source> <target>'" % line_number
                )
            source = _parse_node_id(fields[0], line_number)
            target = _parse_node_id(fields[1], line_number)
            nodes.add(source)
            nodes.add(target)
            edge = (source, target)
            if edge not in seen:
                seen.add(edge)
                edges.append(edge)
    return nodes, edges
