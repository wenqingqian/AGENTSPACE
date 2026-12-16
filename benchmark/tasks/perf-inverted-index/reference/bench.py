"""Micro-benchmark for searchindex.

Prints the median runtime of one full workload and a checksum of the results.
The dataset here is small; use it for quick iteration only.
"""

import hashlib
import json
import random
import statistics
import sys
import time

from searchindex import Index

SEED = 20260101
DOC_COUNT = 1600
QUERY_COUNT = 120
VOCAB_SIZE = 140
LIMIT = 10


def build_dataset():
    rng = random.Random(SEED)
    vocabulary = ["term%03d" % i for i in range(VOCAB_SIZE)]
    weights = [1.0 / (rank + 4) for rank in range(VOCAB_SIZE)]
    documents = []
    for number in range(DOC_COUNT):
        length = rng.randint(7, 13)
        words = rng.choices(vocabulary, weights=weights, k=length)
        if number % 5 == 0:
            words = [word.upper() for word in words[:2]] + words[2:]
        text = ", ".join(words)
        documents.append(("doc%05d" % number, text))

    queries = []
    for number in range(QUERY_COUNT):
        if number % 11 == 0:
            queries.append("")
            continue
        if number % 13 == 0:
            queries.append("missingterm")
            continue
        terms = rng.choices(vocabulary, weights=weights, k=rng.randint(1, 3))
        if number % 7 == 0:
            terms.append(terms[0])
        queries.append(" ".join(terms))
    return documents, queries


def run_once(documents, queries):
    started = time.perf_counter()
    index = Index(documents)
    results = [index.search(query, limit=LIMIT) for query in queries]
    return time.perf_counter() - started, results


def checksum(results):
    payload = json.dumps(results, separators=(",", ":"), sort_keys=True)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:16]


def main():
    documents, queries = build_dataset()
    timings = []
    last = None
    for _ in range(3):
        elapsed, last = run_once(documents, queries)
        timings.append(elapsed)
    print("documents=%d queries=%d" % (len(documents), len(queries)))
    print("median_seconds=%.4f" % statistics.median(timings))
    print("checksum=%s" % checksum(last))
    return 0


if __name__ == "__main__":
    sys.exit(main())
