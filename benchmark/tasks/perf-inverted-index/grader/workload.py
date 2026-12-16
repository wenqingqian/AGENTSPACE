"""Hidden workload for perf-inverted-index.

The parent process builds the corpus from a fixed seed and computes the
expected results with an independent implementation. Each measured run is a
fresh subprocess that imports the candidate package and times index
construction plus every query.
"""

import hashlib
import json
import os
import random
import re
import sys
import time
from collections import Counter

SEED = 7719
DOC_COUNT = 3000
QUERY_COUNT = 300
VOCAB_SIZE = 150
MIN_DOC_TERMS = 4
MAX_DOC_TERMS = 7
RESULT_LIMIT = 10

_WORD_RE = re.compile(r"[a-z0-9]+")


def build_dataset():
    rng = random.Random(SEED)
    vocabulary = ["term%03d" % i for i in range(VOCAB_SIZE)]
    weights = [1.0 / (rank + 3) for rank in range(VOCAB_SIZE)]

    documents = []
    for number in range(DOC_COUNT):
        length = rng.randint(MIN_DOC_TERMS, MAX_DOC_TERMS)
        words = rng.choices(vocabulary, weights=weights, k=length)
        if number % 6 == 0:
            words.append(words[0])
        if number % 9 == 0:
            words[0] = words[0].upper()
        separator = ", " if number % 3 == 0 else " "
        documents.append(["doc%05d" % number, separator.join(words)])

    queries = []
    for number in range(QUERY_COUNT):
        marker = number % 17
        if marker == 0:
            queries.append("")
            continue
        if marker == 1:
            queries.append("unknown%02d --" % (number % 5))
            continue
        terms = rng.choices(vocabulary, weights=weights, k=rng.randint(1, 3))
        if marker == 3:
            terms.append(terms[0])
        queries.append(" ".join(terms))

    return {"documents": documents, "queries": queries}


def write_dataset(path):
    dataset = build_dataset()
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(dataset, handle, separators=(",", ":"))
    return dataset


def oracle_results(dataset):
    """Independent spec implementation used as the expected answer."""
    documents = []
    for doc_id, text in dataset["documents"]:
        documents.append((doc_id, Counter(_WORD_RE.findall(text.lower()))))

    results = []
    for query in dataset["queries"]:
        terms = _WORD_RE.findall(query.lower())
        scored = []
        for doc_id, counts in documents:
            score = 0
            for term in terms:
                score += counts.get(term, 0)
            if score > 0:
                scored.append((-score, doc_id))
        scored.sort()
        results.append([doc_id for _negative_score, doc_id in scored[:RESULT_LIMIT]])
    return results


def canonical_hash(results):
    payload = json.dumps(results, separators=(",", ":"), sort_keys=True)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def child_main(workdir, data_path):
    """Entry point executed inside a measured subprocess."""
    workdir = os.path.abspath(workdir)
    sys.path.insert(0, workdir)
    from searchindex import Index  # noqa: WPS433 - imported from the candidate tree

    with open(data_path, "r", encoding="utf-8") as handle:
        dataset = json.load(handle)
    documents = [(doc_id, text) for doc_id, text in dataset["documents"]]
    queries = dataset["queries"]

    started = time.perf_counter()
    index = Index(documents)
    results = [index.search(query, limit=RESULT_LIMIT) for query in queries]
    elapsed = time.perf_counter() - started

    payload = {
        "seconds": elapsed,
        "sha256": canonical_hash(results),
        "result_count": sum(len(item) for item in results),
    }
    print("RESULT " + json.dumps(payload, separators=(",", ":")))
