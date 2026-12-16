"""Summary assembly over one streaming pass."""

from . import endpoints, percentile, reader, schema

TOP_ENDPOINT_LIMIT = 5


def analyze(path):
    """Return the documented summary dict for one JSONL file."""
    groups = {}
    endpoint_counts = {}
    minute_cache = {}
    total = 0
    error_count = 0

    for raw in reader.iter_json_lines(path):
        record = schema.normalize(raw, minute_cache)
        if record is None:
            continue
        minute, service, status_class, latency, endpoint, is_error = record
        total += 1
        if is_error:
            error_count += 1

        key = (minute, service, status_class)
        bucket = groups.get(key)
        if bucket is None:
            groups[key] = [1, [latency]]
        else:
            bucket[0] += 1
            bucket[1].append(latency)

        endpoint_counts[endpoint] = endpoint_counts.get(endpoint, 0) + 1

    rows = []
    for key in sorted(groups):
        minute, service, status_class = key
        count, latencies = groups[key]
        p50, p95 = percentile.both_percentiles(latencies)
        rows.append(
            {
                "minute": minute,
                "service": service,
                "status_class": status_class,
                "count": count,
                "p50_ms": p50,
                "p95_ms": p95,
            }
        )

    top = endpoints.top_endpoints(endpoint_counts, TOP_ENDPOINT_LIMIT)
    if total:
        error_rate_pct = (200 * error_count + total) // (2 * total)
    else:
        error_rate_pct = 0

    return {
        "total": total,
        "error_count": error_count,
        "error_rate_pct": error_rate_pct,
        "groups": rows,
        "top_endpoints": top,
    }
