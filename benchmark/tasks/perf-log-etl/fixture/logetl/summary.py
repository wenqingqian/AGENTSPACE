"""Summary assembly."""

from . import aggregate, endpoints, percentile, stats

TOP_ENDPOINT_LIMIT = 5


def analyze(path):
    """Return the documented summary dict for one JSONL file."""
    total, error_count = stats.summarize(path)
    groups = aggregate.collect(path)

    rows = []
    for key in sorted(groups):
        minute, service, status_class = key
        latencies = groups[key]
        p50, p95 = percentile.group_percentiles(latencies)
        rows.append(
            {
                "minute": minute,
                "service": service,
                "status_class": status_class,
                "count": len(latencies),
                "p50_ms": p50,
                "p95_ms": p95,
            }
        )

    top = endpoints.top_endpoints(path, TOP_ENDPOINT_LIMIT)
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
