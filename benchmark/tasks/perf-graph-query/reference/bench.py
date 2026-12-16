#!/usr/bin/env python3
"""Small deterministic benchmark for graphkit."""

import hashlib
import json
import os
import random
import statistics
import tempfile
import time

from graphkit import Graph, run_batch

NODE_COUNT = 6000
CLUSTER_SIZE = 150
EDGE_COUNT = 24000
QUERY_COUNT = 300
PROBE_COUNT = 20
SEED = 20240601
RUNS = 3


def build_edges(rng, node_count, edge_count, cluster_size):
    cluster_count = node_count // cluster_size
    edges = []
    seen = set()

    def add(source, target):
        edge = (source, target)
        if edge in seen:
            return
        seen.add(edge)
        edges.append(edge)

    for source in range(node_count):
        base = (source // cluster_size) * cluster_size
        add(source, base + rng.randrange(cluster_size))

    while len(edges) < edge_count:
        if rng.random() < 0.88:
            cluster = rng.randrange(cluster_count)
            base = cluster * cluster_size
            source = base + rng.randrange(cluster_size)
            target = base + rng.randrange(cluster_size)
        else:
            source = rng.randrange(node_count)
            target = rng.randrange(node_count)
        add(source, target)
    return edges


def build_queries(rng, node_count, cluster_size, query_count):
    cluster_count = node_count // cluster_size
    queries = []
    for _ in range(query_count):
        roll = rng.random()
        kind = "reach" if rng.random() < 0.5 else "dist"
        if queries and roll < 0.15:
            kind, a, b = queries[rng.randrange(len(queries))]
        elif roll < 0.35:
            a = rng.randrange(node_count)
            b = a
        elif roll < 0.70:
            cluster = rng.randrange(cluster_count)
            base = cluster * cluster_size
            a = base + rng.randrange(cluster_size)
            b = base + rng.randrange(cluster_size)
        else:
            a = rng.randrange(node_count)
            b = rng.randrange(node_count)
        queries.append((kind, a, b))
    return queries


def write_graph(path, edges):
    with open(path, "w", encoding="utf-8") as handle:
        for source, target in edges:
            handle.write("%d %d\n" % (source, target))


def main():
    rng = random.Random(SEED)
    edges = build_edges(rng, NODE_COUNT, EDGE_COUNT, CLUSTER_SIZE)
    queries = build_queries(rng, NODE_COUNT, CLUSTER_SIZE, QUERY_COUNT)
    probes = [rng.randrange(NODE_COUNT) for _ in range(PROBE_COUNT)]

    with tempfile.TemporaryDirectory() as directory:
        path = os.path.join(directory, "graph.txt")
        write_graph(path, edges)

        timings = []
        checksum = ""
        for run in range(RUNS):
            started = time.perf_counter()
            graph = Graph.load(path)
            results = run_batch(graph, queries)
            neighbors = [graph.neighbors(node) for node in probes]
            elapsed = time.perf_counter() - started
            timings.append(elapsed)
            payload = json.dumps(
                {"batch": results, "neighbors": neighbors},
                sort_keys=True,
                separators=(",", ":"),
            )
            checksum = hashlib.sha256(payload.encode("utf-8")).hexdigest()
            print("run %d: %.4fs" % (run + 1, elapsed))

    print("nodes=%d edges=%d queries=%d" % (NODE_COUNT, len(edges), QUERY_COUNT))
    print("median: %.4fs" % statistics.median(timings))
    print("checksum: %s" % checksum)


if __name__ == "__main__":
    main()
