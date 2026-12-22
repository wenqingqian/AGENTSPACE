"""Token / cost / tool-call / model extraction for Benchmark v2.

Priority:
1. Custom driver sidecar `usage-<session>.json` or `usage.json` in run_dir (most
   accurate; documented schema). Fields accepted:
     model, input_tokens (or uncached_input_tokens + cached_input_tokens),
     cached_input_tokens (or cache_read_input_tokens / cache_read_tokens),
     output_tokens, cost_usd (or total_cost), tool_calls.
2. JSON events or JSON objects embedded in the session stdout/stderr logs
   (common keys: input_tokens / inputTokens, output_tokens / outputTokens,
   cache_read_input_tokens / cached_input_tokens / cacheReadTokens,
   cost_usd / total_cost / cost). Identical repeated usage snapshots are
   deduplicated by canonical payload hash before summing.

Missing data is reported as None with usage_source='unavailable' (never faked 0).
"""

import json
from pathlib import Path

from common import read_json


def _num(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else None


def _extract_from_dict(d):
    if not isinstance(d, dict):
        return None, None, None
    cached = None
    for k in ("cached_input_tokens", "cache_read_input_tokens", "cacheReadTokens", "cache_read_tokens"):
        if _num(d.get(k)) is not None:
            cached = _num(d[k])
            break
    uncached = None
    for k in ("uncached_input_tokens", "uncachedInputTokens"):
        if _num(d.get(k)) is not None:
            uncached = _num(d[k])
            break
    total_in = None
    for k in ("input_tokens", "inputTokens", "prompt_tokens"):
        if _num(d.get(k)) is not None:
            total_in = _num(d[k])
            break
    if uncached is None and total_in is not None:
        uncached = max(0, total_in - (cached or 0))
    out_tok = None
    for k in ("output_tokens", "outputTokens", "completion_tokens"):
        if _num(d.get(k)) is not None:
            out_tok = _num(d[k])
            break
    cost = None
    for k in ("cost_usd", "total_cost", "cost", "usd"):
        if _num(d.get(k)) is not None:
            cost = _num(d[k])
            break
    model = None
    for k in ("model", "model_id", "modelId"):
        if isinstance(d.get(k), str) and d[k].strip() and len(d[k]) < 120:
            model = d[k].strip()
            break
    return (uncached, cached, out_tok), cost, (model,)


def _norm_sidecar(d):
    if not isinstance(d, dict):
        return None
    (uncached, cached, out_tok), cost, (model,) = _extract_from_dict(d)
    tools = d.get("tool_calls")
    tools = int(tools) if isinstance(tools, int) and tools >= 0 else None
    return {
        "uncached_input_tokens": uncached,
        "cached_input_tokens": cached,
        "output_tokens": out_tok,
        "cost_usd": cost,
        "tool_calls": tools,
        "model": model,
    }


def _walk_json(obj, acc_usage, models, tools_list):
    if isinstance(obj, dict):
        usage_dict = None
        if isinstance(obj.get("usage"), dict):
            usage_dict = obj["usage"]
        elif any(k in obj for k in ("input_tokens", "inputTokens", "output_tokens", "outputTokens")):
            usage_dict = obj
        if usage_dict is not None:
            key = json.dumps(usage_dict, sort_keys=True, separators=(",", ":"))
            if key not in acc_usage:
                acc_usage[key] = usage_dict
        t = obj.get("type")
        if t in ("tool_call", "tool_use", "tool-call"):
            tools_list.append(1)
        if isinstance(obj.get("model"), str) and obj["model"].strip():
            models.append(obj["model"].strip())
        for v in obj.values():
            _walk_json(v, acc_usage, models, tools_list)
    elif isinstance(obj, list):
        for item in obj:
            _walk_json(item, acc_usage, models, tools_list)


def parse_session_usage(run_dir, session_name, log_path, err_path, fallback_model=None):
    run_dir = Path(run_dir)
    for cand in (run_dir / f"usage-{session_name}.json", run_dir / "usage.json" if session_name in ("main", "only", "session_b") else None):
        if cand is not None and cand.is_file():
            d = _norm_sidecar(read_json(cand))
            if d:
                d["model"] = d["model"] or fallback_model or "unknown"
                d["usage_source"] = f"sidecar:{cand.name}"
                d["has_tokens"] = d["output_tokens"] is not None or d["uncached_input_tokens"] is not None
                return d

    acc_usage, models, tools_list = {}, [], []
    for lp in (log_path, err_path):
        p = Path(lp) if lp else None
        if not p or not p.is_file():
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        stripped = text.strip()
        if stripped.startswith("{") or stripped.startswith("["):
            try:
                _walk_json(json.loads(stripped), acc_usage, models, tools_list)
                continue
            except Exception:
                pass
        for line in text.splitlines():
            s = line.strip()
            if s.startswith("{") or s.startswith("["):
                try:
                    _walk_json(json.loads(s), acc_usage, models, tools_list)
                except Exception:
                    continue

    uncached = cached = out_tok = cost = None
    if acc_usage:
        uncached = cached = out_tok = 0
        cost_sum = 0.0
        cost_seen = False
        for u in acc_usage.values():
            (u_unc, u_cac, u_out), u_cost, _ = _extract_from_dict(u)
            uncached += u_unc or 0
            cached += u_cac or 0
            out_tok += u_out or 0
            if u_cost is not None:
                cost_sum += u_cost
                cost_seen = True
        if cost_seen:
            cost = cost_sum
    model = models[0] if models else (fallback_model or "unknown")
    has_tokens = out_tok is not None or (uncached is not None and uncached > 0)
    return {
        "uncached_input_tokens": uncached if has_tokens else None,
        "cached_input_tokens": cached if has_tokens else None,
        "output_tokens": out_tok if has_tokens else None,
        "cost_usd": cost,
        "tool_calls": len(tools_list) if tools_list else None,
        "model": model,
        "usage_source": "log-json" if has_tokens else "unavailable",
        "has_tokens": bool(has_tokens),
    }


def sum_session_usages(usages):
    keys = ("uncached_input_tokens", "cached_input_tokens", "output_tokens", "cost_usd", "tool_calls")
    out = {}
    for k in keys:
        vals = [u[k] for u in usages if isinstance(u.get(k), (int, float))]
        out[k] = sum(vals) if vals else None
    models = []
    for u in usages:
        m = u.get("model")
        if m and m != "unknown" and m not in models:
            models.append(m)
    out["model"] = ", ".join(models) if models else (usages[0].get("model", "unknown") if usages else "unknown")
    sources = sorted({u.get("usage_source", "unavailable") for u in usages})
    out["usage_source"] = "+".join(sources)
    out["sessions_with_tokens"] = sum(1 for u in usages if u.get("has_tokens"))
    out["sessions_total"] = len(usages)
    return out
