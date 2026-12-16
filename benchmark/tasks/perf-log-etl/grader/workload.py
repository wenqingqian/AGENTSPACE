"""Hidden workload for perf-log-etl.

The parent process writes a deterministic JSONL file from a fixed seed and
computes the expected summary with an independent implementation. Each
measured run is a fresh subprocess that imports the candidate package and times
one ``analyze`` call over that file.
"""

import hashlib
import json
import os
import random
import re
import sys
import time
from datetime import datetime, timedelta

SEED = 60607
LINE_COUNT = 43000
MINUTE_SPAN = 180
SERVICE_COUNT = 7
RESOURCE_COUNT = 20
ENDPOINT_IDS = 25
RESULT_LIMIT = 5

SERVICES = [
    "api",
    "auth",
    "billing",
    "dashboard",
    "gateway",
    "search",
    "worker",
]
RESOURCES = [
    "accounts",
    "alerts",
    "audits",
    "carts",
    "checks",
    "events",
    "exports",
    "files",
    "groups",
    "invoices",
    "jobs",
    "labels",
    "metrics",
    "orders",
    "payments",
    "reports",
    "sessions",
    "tokens",
    "users",
    "webhooks",
]
STATUSES = [
    200,
    200,
    200,
    201,
    202,
    204,
    301,
    302,
    400,
    401,
    403,
    404,
    409,
    422,
    429,
    500,
    500,
    502,
    503,
    504,
]
BASE = datetime(2026, 3, 1, 0, 0, 0)
_TS_RE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")
_TS_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


def _endpoint(rng):
    return "/api/v%d/%s/%d" % (
        rng.randint(1, 4),
        RESOURCES[rng.randrange(RESOURCE_COUNT)],
        rng.randrange(ENDPOINT_IDS),
    )


def build_dataset():
    """Return the JSONL file content as a list of lines."""
    rng = random.Random(SEED)
    lines = []
    for number in range(LINE_COUNT):
        if number % 61 == 0:
            lines.append("not json {")
            continue
        if number % 89 == 0:
            lines.append("[1, 2, 3]")
            continue
        if number % 113 == 0:
            lines.append("")
            continue

        moment = BASE + timedelta(
            minutes=rng.randrange(MINUTE_SPAN), seconds=rng.randrange(60)
        )
        status = STATUSES[rng.randrange(len(STATUSES))]
        latency = (
            rng.randint(1, 500)
            if rng.randrange(10)
            else rng.randint(501, 5000)
        )
        record = {
            "ts": moment.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "service": SERVICES[rng.randrange(SERVICE_COUNT)],
            "status": status,
            "latency_ms": latency,
            "endpoint": _endpoint(rng),
            "request_id": "req-%08d" % number,
        }

        if number % 97 == 0:
            del record["endpoint"]
        elif number % 101 == 0:
            record["status"] = 99
        elif number % 103 == 0:
            record["latency_ms"] = -5
        elif number % 107 == 0:
            record["ts"] = "2026-02-30T00:00:00Z"
        elif number % 109 == 0:
            record["status"] = True
        elif number % 127 == 0:
            record["endpoint"] = ""
        elif number % 131 == 0:
            record["ts"] = "2026-03-01 00:00:00"

        lines.append(json.dumps(record, separators=(",", ":")))
    return lines


def write_dataset(path):
    lines = build_dataset()
    with open(path, "w", encoding="utf-8") as handle:
        for item in lines:
            handle.write(item)
            handle.write("\n")
    return lines


def _normalize(raw):
    """Independent validation used by the expected-answer oracle."""
    if not isinstance(raw, dict):
        return None
    timestamp = raw.get("ts")
    if not isinstance(timestamp, str) or not _TS_RE.match(timestamp):
        return None
    try:
        datetime.strptime(timestamp, _TS_FORMAT)
    except ValueError:
        return None
    service = raw.get("service")
    if not isinstance(service, str) or not service:
        return None
    status = raw.get("status")
    if isinstance(status, bool) or not isinstance(status, int) or status < 100 or status > 599:
        return None
    latency = raw.get("latency_ms")
    if isinstance(latency, bool) or not isinstance(latency, int) or latency < 0:
        return None
    endpoint = raw.get("endpoint")
    if not isinstance(endpoint, str) or not endpoint:
        return None
    return (
        timestamp[:16],
        service,
        "%dxx" % (status // 100),
        latency,
        endpoint,
        status >= 500,
    )


def _nearest_rank(ordered, percent):
    rank = (percent * len(ordered) + 99) // 100
    if rank < 1:
        rank = 1
    return ordered[rank - 1]


def expected_summary(path):
    """Compute the spec summary without importing the candidate package."""
    groups = {}
    endpoints = {}
    total = 0
    error_count = 0
    with open(path, "r", encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line:
                continue
            try:
                raw = json.loads(line)
            except ValueError:
                continue
            record = _normalize(raw)
            if record is None:
                continue
            minute, service, status_class, latency, endpoint, error = record
            total += 1
            if error:
                error_count += 1
            key = (minute, service, status_class)
            bucket = groups.get(key)
            if bucket is None:
                groups[key] = [latency]
            else:
                bucket.append(latency)
            endpoints[endpoint] = endpoints.get(endpoint, 0) + 1

    rows = []
    for key in sorted(groups):
        minute, service, status_class = key
        latencies = sorted(groups[key])
        rows.append(
            {
                "minute": minute,
                "service": service,
                "status_class": status_class,
                "count": len(latencies),
                "p50_ms": _nearest_rank(latencies, 50),
                "p95_ms": _nearest_rank(latencies, 95),
            }
        )

    ranked = sorted(endpoints.items(), key=lambda item: (-item[1], item[0]))
    top = [{"endpoint": name, "count": count} for name, count in ranked[:RESULT_LIMIT]]
    rate = (200 * error_count + total) // (2 * total) if total else 0
    return {
        "total": total,
        "error_count": error_count,
        "error_rate_pct": rate,
        "groups": rows,
        "top_endpoints": top,
    }


def canonical_hash(summary):
    payload = json.dumps(summary, separators=(",", ":"), sort_keys=True)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def child_main(workdir, data_path):
    """Entry point executed inside a measured subprocess."""
    workdir = os.path.abspath(workdir)
    sys.path.insert(0, workdir)
    from logetl import analyze  # noqa: WPS433 - imported from the candidate tree

    started = time.perf_counter()
    summary = analyze(data_path)
    elapsed = time.perf_counter() - started

    payload = {
        "seconds": elapsed,
        "sha256": canonical_hash(summary),
        "total": summary.get("total") if isinstance(summary, dict) else None,
    }
    print("RESULT " + json.dumps(payload, separators=(",", ":")))
