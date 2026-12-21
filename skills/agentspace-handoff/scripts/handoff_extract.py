#!/usr/bin/env python3
"""Build or validate a layered handoff draft.

Produce mode reads a session transcript, removes low-value repetition, keeps a
budgeted recent window, and fills the handoff template. Check mode
validates section presence, placeholder fill state and token budgets.

The ZCode adapter opens the platform database read-only. Nothing here writes
outside the requested output file, and no network access is used.
"""

import argparse
import json
import os
import re
import sqlite3
import sys

PROFILES = {
    "compact": 12000,
    "standard": 20000,
    "deep": 24000,
    "max": 30000,
}
DEFAULT_PROFILE = "deep"
RECENT_SHARE = 0.58

USER_CLIP = 4000
ASSISTANT_CLIP = 4000
TOOL_ARGS_CLIP = 2000
TOOL_RESULT_CLIP = 2000
ERROR_CLIP = 4000
DIFF_CLIP = 8000

READ_TOOLS = (
    "read_file",
    "read_files",
    "read_many_files",
    "read",
    "view",
    "cat",
    "open_file",
)
READ_PATH_KEYS = ("path", "file_path", "filePath", "filename", "file", "target_file")

REQUIRED_SECTIONS = (
    "How to resume",
    "Project context",
    "Objective & constraints",
    "Current state",
    "Session evolution",
    "Decisions & rationale",
    "Dead ends / do not retry",
    "This session",
    "Next steps",
    "Open questions",
    "Files & verification",
    "References",
    "Recent window (mechanically extracted, budgeted)",
)
META_MARKER = "<!-- HANDOFF_META -->"
TIMELINE_MARKER = "<!-- HANDOFF_TIMELINE -->"
RECENT_MARKER = "<!-- HANDOFF_RECENT_WINDOW -->"


def estimate_tokens(text):
    """Conservative mixed ASCII/CJK estimate; never a tokenizer claim."""
    if not text:
        return 0
    ascii_chars = 0
    for ch in text:
        if ord(ch) < 128:
            ascii_chars += 1
    non_ascii = len(text) - ascii_chars
    return int(round(ascii_chars / 4.0 + non_ascii * 1.2))


def clip(text, limit):
    if text is None:
        return ""
    text = str(text)
    if len(text) <= limit:
        return text
    head = max(1, limit * 2 // 3)
    tail = max(0, limit - head)
    removed = len(text) - head - tail
    if tail:
        return text[:head] + "\n...[truncated %d chars]...\n" % removed + text[-tail:]
    return text[:head] + "\n...[truncated %d chars]..." % removed


def as_text(value):
    if value is None:
        return ""
    if isinstance(value, str):
        return value
    if isinstance(value, (int, float, bool)):
        return str(value)
    if isinstance(value, list):
        parts = []
        for item in value:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict):
                if "text" in item:
                    parts.append(as_text(item.get("text")))
                elif item.get("type") in ("image", "input_image"):
                    parts.append("[image]")
                elif item.get("type") in ("file", "input_file"):
                    parts.append("[file: %s]" % (item.get("path") or item.get("name") or "attachment"))
                else:
                    parts.append(json.dumps(item, ensure_ascii=False))
            else:
                parts.append(as_text(item))
        return "\n".join(p for p in parts if p)
    if isinstance(value, dict):
        if "text" in value:
            return as_text(value.get("text"))
        if "output" in value:
            return as_text(value.get("output"))
        if "content" in value:
            return as_text(value.get("content"))
        return json.dumps(value, ensure_ascii=False)
    return str(value)


def is_error_text(text):
    low = (text or "").lower()
    return (
        text.startswith("Error")
        or text.startswith("Traceback")
        or "error:" in low[:400]
        or "exception" in low[:400]
        or "failed" in low[:400]
    )


def is_diff_text(text):
    return "diff --git " in (text or "") or ("\n+++" in (text or "") and "\n---" in (text or ""))


def tool_path(tool, args):
    if tool not in READ_TOOLS:
        return ""
    if isinstance(args, dict):
        for key in READ_PATH_KEYS:
            if args.get(key):
                return str(args.get(key))
        return ""
    text = as_text(args)
    match = re.search(r'(?:path|file)[=:]\s*"?([^",\n]+)', text, re.I)
    return match.group(1).strip() if match else ""


def tool_call_event(tool, args, call_id=""):
    return {
        "role": "assistant",
        "kind": "tool_call",
        "tool": tool or "tool",
        "args": as_text(args),
        "call_id": call_id or "",
        "text": "",
        "result": "",
        "path": tool_path(tool, args),
    }


def tool_result_event(tool, result, call_id="", error=None):
    error_flag = bool(error) or is_error_text(result)
    return {
        "role": "tool",
        "kind": "error" if error_flag else "tool_result",
        "tool": tool or "tool",
        "args": "",
        "call_id": call_id or "",
        "text": "",
        "result": as_text(result),
        "path": "",
    }


def message_event(role, text):
    role = "user" if role == "user" else "assistant"
    return {
        "role": role,
        "kind": "message",
        "tool": "",
        "args": "",
        "call_id": "",
        "text": as_text(text),
        "result": "",
        "path": "",
    }


def events_from_content(role, content):
    events = []
    if content is None:
        return events
    if isinstance(content, str):
        return [message_event(role, content)] if content.strip() else []
    if isinstance(content, dict):
        return events_from_content(role, [content])
    if not isinstance(content, list):
        return [message_event(role, content)]

    for block in content:
        if isinstance(block, str):
            if block.strip():
                events.append(message_event(role, block))
            continue
        if not isinstance(block, dict):
            if block is not None:
                events.append(message_event(role, block))
            continue
        block_type = block.get("type", "")
        if block_type in ("thinking", "reasoning", "redacted_thinking"):
            continue
        if block_type in ("tool_use", "function_call", "custom_tool_call"):
            events.append(
                tool_call_event(
                    block.get("name") or block.get("tool") or "",
                    block.get("input", block.get("arguments", "")),
                    block.get("id") or block.get("call_id") or "",
                )
            )
            continue
        if block_type in ("tool_result", "function_call_output", "custom_tool_call_output"):
            events.append(
                tool_result_event(
                    block.get("name") or block.get("tool") or "",
                    block.get("content", block.get("output", "")),
                    block.get("tool_use_id") or block.get("call_id") or "",
                    block.get("is_error"),
                )
            )
            continue
        if block_type in ("image", "input_image"):
            events.append(message_event(role, "[image omitted]"))
            continue
        if block_type in ("file", "input_file"):
            events.append(message_event(role, "[file: %s]" % (block.get("path") or block.get("name") or "attachment")))
            continue
        if block_type in ("text", "input_text", "output_text", ""):
            text = block.get("text", block.get("content", ""))
            if as_text(text).strip():
                events.append(message_event(role, text))
            continue
        text = block.get("text", block.get("content", ""))
        if as_text(text).strip():
            events.append(message_event(role, text))
    return events


def events_from_opencode_parts(role, parts):
    events = []
    for part in parts or []:
        if not isinstance(part, dict):
            continue
        part_type = part.get("type", "")
        if part_type in ("reasoning", "step-start", "step-finish", "compaction", "timeline"):
            continue
        if part_type == "text":
            text = part.get("text", "")
            if as_text(text).strip():
                events.append(message_event(role, text))
            continue
        if part_type == "tool":
            state = part.get("state") or {}
            tool = part.get("tool") or part.get("name") or ""
            events.append(tool_call_event(tool, state.get("input", ""), part.get("callID") or ""))
            status = state.get("status", "")
            if status == "completed":
                events.append(tool_result_event(tool, state.get("output", ""), part.get("callID") or ""))
            elif status == "error":
                events.append(
                    tool_result_event(tool, state.get("error") or state.get("output", ""), part.get("callID") or "", True)
                )
            continue
        if part_type == "file":
            events.append(message_event(role, "[file: %s]" % (part.get("path") or part.get("name") or "attachment")))
    return events


def normalize_record(obj):
    if isinstance(obj, str):
        return events_from_content("user", obj)
    if not isinstance(obj, dict):
        return []

    # OpenCode export: {"info": {"role": ...}, "parts": [...]}
    if isinstance(obj.get("info"), dict) and isinstance(obj.get("parts"), list):
        role = obj["info"].get("role", "assistant")
        if role in ("user", "assistant"):
            return events_from_opencode_parts(role, obj["parts"])
        return []

    # Claude Code / generic wrapper: {"type": "...", "message": {...}}
    message = obj.get("message")
    if isinstance(message, dict):
        role = message.get("role") or obj.get("type") or ""
        if role in ("user", "assistant"):
            return events_from_content(role, message.get("content"))
        if role in ("system", "developer"):
            return []

    # Codex rollout: {"type": "response_item", "payload": {...}}
    payload = obj.get("payload")
    if isinstance(payload, dict):
        payload_type = payload.get("type", "")
        if payload_type == "message":
            role = payload.get("role", "assistant")
            if role in ("user", "assistant"):
                return events_from_content(role, payload.get("content"))
            return []
        if payload_type in ("function_call", "custom_tool_call"):
            return [
                tool_call_event(
                    payload.get("name") or payload.get("tool") or "",
                    payload.get("arguments", payload.get("input", "")),
                    payload.get("call_id") or payload.get("id") or "",
                )
            ]
        if payload_type in ("function_call_output", "custom_tool_call_output"):
            return [
                tool_result_event(
                    payload.get("name") or payload.get("tool") or "",
                    payload.get("output", payload.get("content", "")),
                    payload.get("call_id") or "",
                )
            ]
        if payload_type in ("reasoning", "local_shell_call", "web_search_call"):
            return []
        text = payload.get("text", payload.get("content", ""))
        if as_text(text).strip():
            return events_from_content(payload.get("role", "assistant"), text)
        return []

    role = obj.get("role", "")
    if role in ("user", "assistant"):
        return events_from_content(role, obj.get("content", obj.get("text", "")))
    if role in ("system", "developer"):
        return []

    obj_type = obj.get("type", "")
    if obj_type in ("user", "assistant"):
        return events_from_content(obj_type, obj.get("content", obj.get("text", "")))
    if obj_type in ("system", "developer"):
        return []

    text = obj.get("text", obj.get("content", ""))
    if as_text(text).strip():
        return events_from_content("user", text)
    return []


def read_jsonl(path):
    events = []
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except ValueError:
                events.append(message_event("user", line))
                continue
            events.extend(normalize_record(obj))
    return events


def read_json(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        data = json.load(handle)
    if isinstance(data, list):
        events = []
        for item in data:
            events.extend(normalize_record(item))
        return events
    if isinstance(data, dict):
        for key in ("messages", "history", "items", "events"):
            if isinstance(data.get(key), list):
                events = []
                for item in data[key]:
                    events.extend(normalize_record(item))
                return events
        return normalize_record(data)
    return []


def read_text(path):
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        text = handle.read()
    events = []
    for chunk in re.split(r"\n\s*\n", text):
        chunk = chunk.strip()
        if chunk:
            events.append(message_event("user", chunk))
    return events


def load_transcript(path):
    if path == "-":
        text = sys.stdin.read()
        events = []
        for chunk in re.split(r"\n\s*\n", text):
            chunk = chunk.strip()
            if chunk:
                events.append(message_event("user", chunk))
        return events, "stdin"
    lower = path.lower()
    if lower.endswith(".jsonl") or lower.endswith(".ndjson"):
        return read_jsonl(path), path
    if lower.endswith(".json"):
        return read_json(path), path
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        first = handle.readline().strip()
    if first.startswith("{"):
        return read_jsonl(path), path
    return read_text(path), path


def open_zcode_db(db_path):
    try:
        from urllib.parse import quote
    except ImportError:  # pragma: no cover - Python 2 guard
        from urllib import quote
    uri = "file:%s?mode=ro" % quote(db_path)
    return sqlite3.connect(uri, uri=True)


def resolve_session(conn, session_id, cwd):
    if session_id:
        return session_id
    # /tmp is a symlink to /private/tmp on macOS; stored session paths may use
    # the logical (PWD) or physical (getcwd) spelling, so try both before giving up.
    candidates = []
    for candidate in (cwd, os.path.realpath(cwd), os.environ.get("PWD", "")):
        if candidate and candidate not in candidates:
            candidates.append(candidate)
    queries = (
        "select id from session where (directory = ? or owner_project_path = ?) "
        "and (parent_id is null or parent_id = '') "
        "and (time_deleted is null or time_deleted = 0) "
        "order by time_updated desc limit 1",
        "select id from session where (directory = ? or owner_project_path = ?) "
        "order by time_updated desc limit 1",
    )
    for candidate in candidates:
        for sql in queries:
            try:
                row = conn.execute(sql, (candidate, candidate)).fetchone()
            except sqlite3.Error:
                row = None
            if row and row[0]:
                return row[0]
    return ""


def read_zcode_db(db_path, session_id, cwd):
    if not os.path.exists(db_path):
        raise RuntimeError("ZCode database not found: %s" % db_path)
    conn = open_zcode_db(db_path)
    try:
        sid = resolve_session(conn, session_id, cwd)
        if not sid:
            raise RuntimeError("no ZCode session found for %s" % cwd)
        sql = (
            "select m.id, m.sequence, m.data, p.id, p.sequence, p.data "
            "from message m left join part p on p.message_id = m.id "
            "where m.session_id = ? "
            "order by coalesce(m.sequence, m.time_created), coalesce(p.sequence, p.time_created)"
        )
        rows = conn.execute(sql, (sid,)).fetchall()
    finally:
        conn.close()

    events = []
    current_message = None
    current_role = ""
    for _mid, _mseq, mdata, pid, _pseq, pdata in rows:
        if pid is None:
            continue
        if current_message != _mid:
            current_message = _mid
            try:
                parsed_message = json.loads(mdata) or {}
                current_role = parsed_message.get("role", "assistant") if isinstance(parsed_message, dict) else "assistant"
            except (ValueError, TypeError):
                current_role = "assistant"
        try:
            part = json.loads(pdata) or {}
        except (ValueError, TypeError):
            continue
        part_type = part.get("type", "")
        if part_type in ("reasoning", "step-start", "step-finish", "compaction", "timeline"):
            continue
        if part_type == "text":
            text = part.get("text", "")
            if as_text(text).strip():
                events.append(message_event(current_role, text))
            continue
        if part_type == "tool":
            state = part.get("state") or {}
            tool = part.get("tool") or part.get("name") or ""
            events.append(tool_call_event(tool, state.get("input", ""), part.get("callID") or ""))
            status = state.get("status", "")
            if status == "completed":
                events.append(tool_result_event(tool, state.get("output", ""), part.get("callID") or ""))
            elif status == "error":
                events.append(
                    tool_result_event(
                        tool,
                        state.get("error") or state.get("output", ""),
                        part.get("callID") or "",
                        True,
                    )
                )
            continue
        if part_type == "file":
            events.append(message_event(current_role, "[file: %s]" % (part.get("path") or part.get("name") or "attachment")))
    return events, "zcode:%s" % sid


def truncate_event(event, result_limit=TOOL_RESULT_CLIP, args_limit=TOOL_ARGS_CLIP):
    clone = dict(event)
    if event["kind"] in ("tool_result", "error"):
        limit = DIFF_CLIP if is_diff_text(event["result"]) else (ERROR_CLIP if event["kind"] == "error" else result_limit)
        clone["result"] = clip(event["result"], limit)
    if event["kind"] == "tool_call":
        clone["args"] = clip(event["args"], args_limit)
    if event["kind"] == "message":
        limit = USER_CLIP if event["role"] == "user" else ASSISTANT_CLIP
        clone["text"] = clip(event["text"], limit)
    return clone


def dedupe_events(events):
    """Collapse repeated reads and identical tool calls without reordering."""
    read_indices = {}
    for index, event in enumerate(events):
        if event["kind"] == "tool_call" and event.get("path"):
            read_indices[event["path"]] = index

    read_counts = {}
    for event in events:
        if event["kind"] == "tool_call" and event.get("path"):
            read_counts[event["path"]] = read_counts.get(event["path"], 0) + 1

    call_counts = {}
    last_call_index = {}
    for index, event in enumerate(events):
        if event["kind"] == "tool_call" and not event.get("path"):
            key = (event["tool"], event["args"])
            call_counts[key] = call_counts.get(key, 0) + 1
            last_call_index[key] = index

    dropped_call_ids = set()
    for index, event in enumerate(events):
        if event["kind"] != "tool_call" or not event.get("call_id"):
            continue
        if event.get("path") and read_indices.get(event["path"]) != index:
            dropped_call_ids.add(event["call_id"])
        if not event.get("path"):
            key = (event["tool"], event["args"])
            if last_call_index.get(key) != index:
                dropped_call_ids.add(event["call_id"])

    output = []
    last_read_note = set()
    for index, event in enumerate(events):
        if event["kind"] in ("tool_result", "error") and event.get("call_id") in dropped_call_ids:
            continue
        if event["kind"] == "tool_call" and event.get("path"):
            path = event["path"]
            if read_indices.get(path) != index:
                continue
            if read_counts.get(path, 1) > 1 and path not in last_read_note:
                output.append(
                    message_event(
                        "assistant",
                        "[read %s: %d earlier reads collapsed; latest result follows]" % (path, read_counts[path] - 1),
                    )
                )
                last_read_note.add(path)
        if event["kind"] == "tool_call" and not event.get("path"):
            key = (event["tool"], event["args"])
            if call_counts.get(key, 1) > 1:
                if last_call_index.get(key) != index:
                    continue
                clone = dict(event)
                clone["args"] = event["args"] + "\n[repeated %d times; earlier results collapsed]" % call_counts[key]
                output.append(clone)
                continue
        output.append(event)
    return output


def event_line(event, compact=False):
    if event["kind"] == "message":
        text = event["text"].strip()
        if not text:
            return ""
        if event["role"] == "user":
            return "[User]: %s" % (clip(text, 1200) if compact else text)
        return "[Assistant]: %s" % (clip(text, 800) if compact else text)
    if event["kind"] == "tool_call":
        args = clip(event["args"], 300 if compact else TOOL_ARGS_CLIP)
        return "[Assistant tool call]: %s(%s)" % (event["tool"], args)
    if event["kind"] == "error":
        return "[Tool error]: %s" % (clip(event["result"], 800 if compact else ERROR_CLIP))
    if event["kind"] == "tool_result":
        if compact:
            return "[Tool result]: %s" % clip(event["result"], 500)
        return "[Tool result]: %s" % event["result"]
    return ""


def render_exchange(events, level):
    lines = []
    for event in events:
        if level >= 3 and event["role"] != "user":
            continue
        if level == 4 and event["role"] != "user":
            continue
        if event["kind"] == "tool_result" and level >= 2:
            continue
        if event["kind"] == "tool_call":
            if level >= 2:
                lines.append("[Assistant tool call]: %s(...)" % event["tool"])
            else:
                args = clip(event["args"], 500 if level >= 1 else TOOL_ARGS_CLIP)
                lines.append("[Assistant tool call]: %s(%s)" % (event["tool"], args))
            continue
        if event["kind"] == "error":
            lines.append("[Tool error]: %s" % clip(event["result"], 1000 if level >= 1 else ERROR_CLIP))
            continue
        if event["kind"] == "tool_result":
            lines.append("[Tool result]: %s" % clip(event["result"], 500 if level >= 1 else TOOL_RESULT_CLIP))
            continue
        text = event["text"].strip()
        if not text:
            continue
        if level >= 4:
            text = clip(text, 500)
        elif level >= 3:
            text = clip(text, 1500)
        lines.append(event_line({"kind": "message", "role": event["role"], "text": text}))
    return "\n".join(line for line in lines if line).strip()


def split_exchanges(events):
    exchanges = []
    current = []
    for event in events:
        if event["kind"] == "message" and event["role"] == "user":
            if current:
                exchanges.append(current)
            current = [event]
        else:
            if not current:
                current = [event]
            else:
                current.append(event)
    if current:
        exchanges.append(current)
    return exchanges


def build_recent(events, budget):
    exchanges = split_exchanges(events)
    rendered = []
    used = 0
    index = len(exchanges) - 1
    while index >= 0:
        exchange = exchanges[index]
        chosen = None
        for level in (0, 1, 2, 3, 4):
            text = render_exchange(exchange, level)
            if not text:
                continue
            tokens = estimate_tokens(text)
            if used + tokens <= budget:
                chosen = (text, tokens)
                break
        if chosen is None:
            # The newest exchange is the working tail; keep its user text even
            # when the exchange is larger than the remaining budget.
            if not rendered:
                user_text = "\n".join(
                    "[User]: %s" % clip(e["text"], 500)
                    for e in exchange
                    if e["kind"] == "message" and e["role"] == "user" and e["text"].strip()
                )
                if user_text:
                    chosen = (user_text, estimate_tokens(user_text))
            if chosen is None:
                break
        used += chosen[1]
        rendered.append(chosen[0])
        index -= 1
    omitted = index + 1
    rendered.reverse()
    if not rendered:
        return "", 0
    prefix = ""
    if omitted:
        prefix = "[%d older %s omitted]\n\n" % (omitted, "exchange" if omitted == 1 else "exchanges")
    text = prefix + "\n\n".join(rendered)
    return text, estimate_tokens(text)


def build_timeline(events, budget):
    lines = []
    for event in events:
        if event["kind"] == "message":
            text = event["text"].strip().replace("\n", " ")
            if not text:
                continue
            prefix = "- U: " if event["role"] == "user" else "- A: "
            lines.append(prefix + clip(text, 300))
        elif event["kind"] == "tool_call":
            lines.append("- T: %s %s" % (event["tool"], clip(event["args"].replace("\n", " "), 160)))
        elif event["kind"] == "error":
            lines.append("- !: %s" % clip(event["result"].replace("\n", " "), 300))
    if not lines:
        return "", 0
    text = "\n".join(lines)
    if estimate_tokens(text) <= budget:
        return text, estimate_tokens(text)
    # Keep the opening context and the most recent work; the middle is
    # recoverable from the recent window and the curated summary.
    while estimate_tokens("\n".join(lines)) > budget and len(lines) > 4:
        middle = len(lines) // 2
        del lines[middle]
    text = "\n".join(lines)
    return text, estimate_tokens(text)


def read_template(path):
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


def fill_template(template, values):
    text = template
    for key, value in values.items():
        text = text.replace("{{%s}}" % key, value)
    return text


def produce(args):
    profile = args.profile or DEFAULT_PROFILE
    budget = args.budget or PROFILES.get(profile, PROFILES[DEFAULT_PROFILE])
    cwd = args.cwd or os.getcwd()
    fallback = False
    if args.transcript:
        events, source = load_transcript(args.transcript)
    elif args.session or args.db:
        db_path = args.db or os.path.expanduser("~/.zcode/cli/db/db.sqlite")
        events, source = read_zcode_db(db_path, args.session, cwd)
    else:
        db_path = os.path.expanduser("~/.zcode/cli/db/db.sqlite")
        try:
            events, source = read_zcode_db(db_path, None, cwd)
        except (RuntimeError, sqlite3.Error) as exc:
            events, source = [], "agent"
            fallback = True
            sys.stderr.write("handoff extractor: %s; using agent-authored fallback\n" % exc)

    if fallback:
        template = read_template(args.template)
        text = fill_template(
            template,
            {
                "NAME": args.name,
                "DATE": args.date,
                "PROFILE": profile,
                "BUDGET": str(budget),
                "TOKENS": "0",
                "SOURCE": source,
                "SOURCE_TOKENS": "0",
                "EVENTS": "0",
            },
        )
        if TIMELINE_MARKER in text:
            text = text.replace(TIMELINE_MARKER, "<!-- No transcript extracted; fill from the session record. -->")
        if RECENT_MARKER in text:
            text = text.replace(RECENT_MARKER, "<!-- No transcript extracted; fill from the session record. -->")
        out_dir = os.path.dirname(os.path.abspath(args.out))
        if out_dir and not os.path.isdir(out_dir):
            os.makedirs(out_dir)
        with open(args.out, "w", encoding="utf-8") as handle:
            handle.write(text)
        manifest = {
            "out": args.out,
            "source": source,
            "events": 0,
            "budget": budget,
            "profile": profile,
            "recent_tokens": 0,
            "timeline_tokens": 0,
            "source_tokens": 0,
            "estimated_tokens": estimate_tokens(text),
        }
        if args.manifest:
            with open(args.manifest, "w", encoding="utf-8") as handle:
                json.dump(manifest, handle, ensure_ascii=False, indent=2)
        print(json.dumps(manifest, ensure_ascii=False))
        return 0

    events = [truncate_event(event) for event in events]
    events = dedupe_events(events)
    recent_budget = int(budget * RECENT_SHARE)
    timeline_budget = max(1000, int(budget * 0.12))
    recent_text, recent_tokens = build_recent(events, recent_budget)
    timeline_text, timeline_tokens = build_timeline(events, timeline_budget)
    source_tokens = sum(estimate_tokens(event_line(event)) for event in events)
    meta = (
        "> Source: %s\n"
        "> Source events: %d | source tokens: ~%d | recent window: ~%d | timeline: ~%d\n"
        % (source, len(events), source_tokens, recent_tokens, timeline_tokens)
    )

    template = read_template(args.template)
    text = fill_template(
        template,
        {
            "NAME": args.name,
            "DATE": args.date,
            "PROFILE": profile,
            "BUDGET": str(budget),
            "TOKENS": str(recent_tokens + timeline_tokens),
            "SOURCE": source,
            "SOURCE_TOKENS": str(source_tokens),
            "EVENTS": str(len(events)),
        },
    )
    if META_MARKER in text:
        text = text.replace(META_MARKER, meta)
    if TIMELINE_MARKER in text:
        text = text.replace(TIMELINE_MARKER, timeline_text or "<!-- No timeline extracted; fill from the session record. -->")
    if RECENT_MARKER in text:
        text = text.replace(RECENT_MARKER, recent_text or "<!-- No recent transcript extracted; fill from the session record. -->")

    out_dir = os.path.dirname(os.path.abspath(args.out))
    if out_dir and not os.path.isdir(out_dir):
        os.makedirs(out_dir)
    with open(args.out, "w", encoding="utf-8") as handle:
        handle.write(text)

    manifest = {
        "out": args.out,
        "source": source,
        "events": len(events),
        "budget": budget,
        "profile": profile,
        "recent_tokens": recent_tokens,
        "timeline_tokens": timeline_tokens,
        "source_tokens": source_tokens,
        "estimated_tokens": estimate_tokens(text),
    }
    if args.manifest:
        with open(args.manifest, "w", encoding="utf-8") as handle:
            json.dump(manifest, handle, ensure_ascii=False, indent=2)
    print(json.dumps(manifest, ensure_ascii=False))
    return 0


def strip_comments(text):
    return re.sub(r"<!--.*?-->", "", text, flags=re.S).strip()


def parse_sections(text):
    sections = {}
    current = ""
    chunks = []
    for line in text.splitlines():
        if line.startswith("## "):
            if current:
                sections[current] = "\n".join(chunks).strip()
            current = line[3:].strip()
            chunks = []
        elif current:
            chunks.append(line)
    if current:
        sections[current] = "\n".join(chunks).strip()
    return sections


def parse_front_matter(text):
    meta = {}
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return meta
    for line in lines[1:]:
        if line.strip() == "---":
            break
        if ":" in line:
            key, value = line.split(":", 1)
            meta[key.strip()] = value.strip()
    return meta


def check(args):
    with open(args.check, "r", encoding="utf-8") as handle:
        text = handle.read()
    meta = parse_front_matter(text)
    sections = parse_sections(text)
    profile = meta.get("profile") or args.profile or DEFAULT_PROFILE
    budget = args.budget or int(meta.get("budget") or PROFILES.get(profile, PROFILES[DEFAULT_PROFILE]))
    report = {
        "file": args.check,
        "budget": budget,
        "profile": profile,
        "sections": {},
        "errors": [],
        "warnings": [],
    }
    for name in REQUIRED_SECTIONS:
        if name not in sections:
            report["errors"].append("missing section: %s" % name)
            continue
        body = sections[name]
        clean = strip_comments(body)
        tokens = estimate_tokens(clean)
        report["sections"][name] = tokens
        if not clean:
            report["errors"].append("empty section: %s" % name)
    total = estimate_tokens(strip_comments(text))
    report["estimated_tokens"] = total
    recent_tokens = report["sections"].get("Recent window (mechanically extracted, budgeted)", 0)
    recent_target = int(budget * RECENT_SHARE)
    report["recent_target"] = recent_target
    source = meta.get("source", "")
    source_tokens = 0
    try:
        source_tokens = int(meta.get("source_tokens", "0"))
    except ValueError:
        source_tokens = 0
    if recent_tokens and recent_tokens < recent_target * 0.5:
        message = "recent window is %d tokens, below half of the %d target" % (recent_tokens, recent_target)
        if args.strict and source_tokens >= recent_target * 2:
            report["errors"].append(message)
        else:
            report["warnings"].append(message)
    min_total = 20000 if profile in ("deep", "max") else int(budget * 0.8)
    if total < min_total:
        message = "total is %d tokens, below the %d-token floor" % (total, min_total)
        if args.strict and profile in ("deep", "max") and source != "agent":
            if not (source_tokens and total >= source_tokens * 0.6):
                report["errors"].append(message)
        else:
            report["warnings"].append(message)
    if total > budget * 1.3:
        report["warnings"].append("total is %d tokens, above 130%% of the %d budget" % (total, budget))

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        print("handoff check: %s" % args.check)
        print("  profile=%s budget=%d estimated=%d" % (profile, budget, total))
        for name in REQUIRED_SECTIONS:
            if name in report["sections"]:
                print("  %5d  %s" % (report["sections"][name], name))
        for warning in report["warnings"]:
            print("  warning: %s" % warning)
        for error in report["errors"]:
            print("  error: %s" % error)
    return 1 if report["errors"] else 0


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build or validate a layered handoff draft.")
    parser.add_argument("--template", help="handoff template path")
    parser.add_argument("--out", help="draft output path")
    parser.add_argument("--manifest", help="optional JSON manifest output")
    parser.add_argument("--name", default="handoff", help="handoff name")
    parser.add_argument("--date", default="", help="creation date (YYYY-MM-DD)")
    parser.add_argument("--profile", default=None, choices=sorted(PROFILES))
    parser.add_argument("--budget", type=int, default=0, help="total token budget")
    parser.add_argument("--transcript", help="JSONL/JSON/Markdown/plain-text transcript path")
    parser.add_argument("--session", help="ZCode session id")
    parser.add_argument("--db", help="ZCode database path (default: ~/.zcode/cli/db/db.sqlite)")
    parser.add_argument("--cwd", help="workspace directory used to resolve the latest ZCode session")
    parser.add_argument("--check", help="validate an existing handoff file instead of producing")
    parser.add_argument("--strict", action="store_true", help="fail on under-budget deep handoffs")
    parser.add_argument("--json", action="store_true", help="JSON output for --check")
    args = parser.parse_args(argv)

    try:
        if args.check:
            return check(args)
        if not args.template or not args.out:
            parser.error("--template and --out are required for produce mode")
        if not args.date:
            args.date = __import__("datetime").date.today().isoformat()
        return produce(args)
    except RuntimeError as exc:
        print("handoff extractor: %s" % exc, file=sys.stderr)
        return 2
    except (IOError, OSError, ValueError, sqlite3.Error) as exc:
        print("handoff extractor: %s" % exc, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
