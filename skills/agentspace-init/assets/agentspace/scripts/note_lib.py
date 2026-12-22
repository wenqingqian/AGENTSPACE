#!/usr/bin/env python3
"""Note memory admission and lifecycle core (stdlib only).

Source of truth is each note file's header fields. `effective_status` is computed
live and drives `notes.md` rebuilds, default `recall` admission and doctor hints:
only `active` (Status active + valid Last verified + non-stale Scope + no active
Topic collision and no supersession cycle) notes enter default views. Non-active
notes stay on disk with lifecycle banners for audit, never deleted here.

CLI (internal helpers):
  note_lib.py active-basenames <root>
  note_lib.py check-notes <root>
"""

import datetime
import hashlib
import math
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile

FIELD_LABELS = {
    "created": "Created",
    "tags": "Tags",
    "source": "Source",
    "status": "Status",
    "last verified": "Last verified",
    "verified commit": "Verified commit",
    "scope": "Scope",
    "topic": "Topic",
    "supersedes": "Supersedes",
    "superseded by": "Superseded by",
    "retracted": "Retracted",
    "current": "Current",
}
FIELD_ORDER = list(FIELD_LABELS.keys())
STATUS_VALUES = ("active", "unverified", "superseded", "retracted")
BANNER_START = "<!-- as-lifecycle:start -->"
BANNER_END = "<!-- as-lifecycle:end -->"
TAG_RE = re.compile(r"^[a-z0-9-]+(/[a-z0-9-]+)*$")
NOTE_COLUMNS = ["Topic", "Tags", "Takeaway", "Source", "Date", "Link"]


def die(msg):
    sys.stderr.write(f"error: {msg}\n")
    raise SystemExit(1)


def today():
    return datetime.date.today().isoformat()


def one_line(value):
    return re.sub(r"\s+", " ", str(value or "")).strip()


def strip_comments(value):
    return re.sub(r"<!--.*?-->", "", str(value or ""), flags=re.S).strip()


def cell(value):
    return one_line(value).replace("|", "\\|")


def git_out(cwd, args, timeout=15):
    try:
        p = subprocess.run(["git"] + args, cwd=str(cwd), capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return 1, ""


def strict_host_root(root):
    root_p = Path(root).resolve()
    host = root_p.parent
    if not (host / ".git").exists():
        return None
    rc, top = git_out(host, ["rev-parse", "--show-toplevel"])
    if rc != 0 or not top or Path(top).resolve() != host:
        return None
    return host


def host_head_sha(root):
    host = strict_host_root(root)
    if host is None:
        return ""
    rc, out = git_out(host, ["rev-parse", "HEAD"])
    return out if rc == 0 and re.fullmatch(r"[0-9a-fA-F]{7,40}", out or "") else ""


def parse_fields(text):
    fields = {}
    for line in text.splitlines():
        if line.startswith("## "):
            break
        m = re.match(r"^>\s*([A-Za-z][A-Za-z ]*?)\s*:\s*(.*)$", line)
        if m:
            key = m.group(1).strip().lower()
            if key in FIELD_LABELS:
                fields[key] = strip_comments(m.group(2))
    return fields


def title_of(text):
    for line in text.splitlines():
        if line.startswith("# "):
            return line[2:].strip()
        if line.startswith("## "):
            break
    return ""


def conclusion_line(text):
    in_section = False
    for line in text.splitlines():
        if re.match(r"^## Conclusion\s*$", line):
            in_section = True
            continue
        if in_section and line.startswith("## "):
            break
        if in_section:
            clean = strip_comments(line)
            if clean:
                return clean
    return ""


def section_text(text, name):
    in_section = False
    out = []
    for line in text.splitlines():
        if re.match(r"^## " + re.escape(name) + r"\s*$", line):
            in_section = True
            continue
        if in_section and line.startswith("## "):
            break
        if in_section and strip_comments(line):
            out.append(strip_comments(line))
    return "\n".join(out)


def replace_section(text, name, body_lines):
    lines = text.splitlines()
    start = None
    end = len(lines)
    for i, line in enumerate(lines):
        if re.match(r"^## " + re.escape(name) + r"\s*$", line):
            start = i
            for j in range(i + 1, len(lines)):
                if lines[j].startswith("## "):
                    end = j
                    break
            break
    if start is None:
        die(f"note template missing section ## {name}")
    new_block = [lines[start], ""] + list(body_lines) + [""]
    return "\n".join(lines[:start] + new_block + lines[end:]).rstrip("\n") + "\n"


def set_fields(text, updates):
    lines = text.splitlines()
    header_end = len(lines)
    for i, line in enumerate(lines):
        if line.startswith("## "):
            header_end = i
            break
    header = []
    body = lines[header_end:]
    seen = set()
    key_map = {v.lower(): k for k, v in FIELD_LABELS.items()}
    for line in lines[:header_end]:
        if BANNER_START in line or BANNER_END in line:
            continue
        if "<!-- as-lifecycle:" in line or re.match(r"^>\s*\*\*(SUPERSEDED|RETRACTED|UNVERIFIED|STALE|CONTESTED)\b", line):
            continue
        m = re.match(r"^>\s*([A-Za-z][A-Za-z ]*?)\s*:\s*(.*)$", line)
        if m:
            key = key_map.get(m.group(1).strip().lower())
            if key is not None and key in updates:
                seen.add(key)
                val = one_line(updates[key])
                if val:
                    header.append(f"> {FIELD_LABELS[key]}: {val}")
                continue
        header.append(line)
    inserts = []
    for key in FIELD_ORDER:
        if key in updates and key not in seen and one_line(updates[key]):
            inserts.append(f"> {FIELD_LABELS[key]}: {one_line(updates[key])}")
    if inserts:
        anchor = 0
        for i, line in enumerate(header):
            if line.startswith(">"):
                anchor = i + 1
        if anchor == 0 and header and header[0].startswith("#"):
            anchor = 1
        header = header[:anchor] + inserts + header[anchor:]
    while header and not header[-1].strip():
        header.pop()
    return "\n".join(header) + "\n\n" + "\n".join(body).lstrip("\n").rstrip("\n") + "\n"


def apply_banner(text, banner_lines):
    lines = text.splitlines()
    out = []
    in_banner = False
    for line in lines:
        if line.strip() == BANNER_START:
            in_banner = True
            continue
        if line.strip() == BANNER_END:
            in_banner = False
            continue
        if not in_banner:
            out.append(line)
    text = "\n".join(out) + "\n"
    text = set_fields_noop_clean(text)
    lines = text.splitlines()
    header_end = len(lines)
    for i, line in enumerate(lines):
        if line.startswith("## "):
            header_end = i
            break
    header = lines[:header_end]
    body = lines[header_end:]
    while header and not header[-1].strip():
        header.pop()
    if banner_lines:
        header += ["", BANNER_START] + list(banner_lines) + [BANNER_END]
    return "\n".join(header) + "\n\n" + "\n".join(body).lstrip("\n").rstrip("\n") + "\n"


def set_fields_noop_clean(text):
    lines = text.splitlines()
    out = []
    blank_run = 0
    for line in lines:
        if not line.strip():
            blank_run += 1
            if blank_run > 1:
                continue
        else:
            blank_run = 0
        out.append(line)
    return "\n".join(out).strip("\n") + "\n"


def atomic_write(path, text):
    path = Path(path)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".note-tmp.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        if path.exists():
            os.chmod(tmp, path.stat().st_mode & 0o777)
        os.replace(tmp, str(path))
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def valid_date(value):
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value or ""):
        return False
    try:
        datetime.date.fromisoformat(value)
        return True
    except ValueError:
        return False


def split_csv(value):
    out = []
    for part in (value or "").split(","):
        part = strip_comments(part).strip()
        if part and part not in out:
            out.append(part)
    return out


def extract_note_refs(value):
    raw = strip_comments(value)
    found = re.findall(r"notes/([A-Za-z0-9][A-Za-z0-9._-]*\.md)", raw)
    if not found and raw:
        for token in raw.split(","):
            token = token.strip()
            m = re.fullmatch(r"(?:notes/)?([A-Za-z0-9][A-Za-z0-9._-]*\.md)", token)
            if m:
                found.append(m.group(1))
    out = []
    for base in found:
        if base not in out:
            out.append(base)
    return out


def normalize_source(value):
    m = re.search(r"\b(plan)\s*:\s*([0-9]+)\b|\b(iteration)_([0-9]+)\b", value or "")
    if not m:
        return ""
    if m.group(1):
        return f"plan:{int(m.group(2)):04d}"
    return f"iteration_{int(m.group(4)):04d}"


def parse_tags_value(value):
    raw = strip_comments(value)
    if not raw:
        return "", []
    items = [t.strip() for t in raw.split(",") if t.strip()]
    return ", ".join(items), items


def valid_scope_entry(entry):
    if not entry or entry.startswith("/") or "\\" in entry:
        return False
    parts = entry.split("/")
    return all(p not in ("", "..") for p in parts)


def evaluate(root, overrides=None):
    root_p = Path(root)
    notes_dir = root_p / "notes"
    paths = sorted(notes_dir.glob("*.md")) if notes_dir.is_dir() else []
    overrides = overrides or {}
    raw_records = {}
    for path in paths:
        base = path.name
        text = overrides.get(base)
        if text is None:
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
        fields = parse_fields(text)
        declared = fields.get("status", "").strip().lower()
        current = fields.get("current", "") or conclusion_line(text)
        tags_disp, tags_list = parse_tags_value(fields.get("tags", ""))
        supersedes = extract_note_refs(fields.get("supersedes", ""))
        superseded_by = extract_note_refs(fields.get("superseded by", ""))
        raw_records[base] = {
            "base": base,
            "rel": f"notes/{base}",
            "path": path,
            "text": text,
            "fields": fields,
            "title": title_of(text) or base[:-3],
            "status": declared,
            "current": current,
            "source": normalize_source(fields.get("source", "")) or fields.get("source", ""),
            "created": fields.get("created", ""),
            "tags": tags_disp,
            "tags_list": tags_list,
            "last_verified": fields.get("last verified", ""),
            "verified_commit": fields.get("verified commit", ""),
            "scopes": split_csv(fields.get("scope", "")),
            "topic": fields.get("topic", ""),
            "supersedes": supersedes,
            "superseded_by": superseded_by,
            "body": section_text(text, "Conclusion") + "\n" + section_text(text, "Details"),
        }

    incoming = {base: [] for base in raw_records}
    for base, rec in raw_records.items():
        for target in rec["supersedes"]:
            if target in incoming:
                incoming[target].append(base)

    for base, rec in raw_records.items():
        resolved_by = list(rec["superseded_by"])
        for src in incoming[base]:
            if src not in resolved_by:
                resolved_by.append(src)
        rec["replacement_refs"] = resolved_by

    edges = {}
    for base, rec in raw_records.items():
        outs = set()
        for nb in rec["superseded_by"]:
            if nb != base:
                outs.add(nb)
        for other_base, other in raw_records.items():
            if base in other["supersedes"] and other_base != base:
                outs.add(other_base)
        edges[base] = outs

    cycle_nodes = set()
    state = {}

    def dfs(node, stack, onstack):
        state[node] = 1
        stack.append(node)
        onstack.add(node)
        for nxt in sorted(edges.get(node, ())):
            if state.get(nxt, 0) == 0:
                dfs(nxt, stack, onstack)
            elif nxt in onstack:
                idx = stack.index(nxt)
                cycle_nodes.update(stack[idx:])
        stack.pop()
        onstack.discard(node)
        state[node] = 2

    sys.setrecursionlimit(max(2000, len(raw_records) * 4 + 100))
    for base in sorted(raw_records):
        if state.get(base, 0) == 0:
            dfs(base, [], set())

    host = strict_host_root(root_p)
    head_sha = host_head_sha(root_p)
    scope_cache = {}

    def scope_problems(scopes, vc):
        cache_key = (vc, tuple(scopes))
        if cache_key in scope_cache:
            return scope_cache[cache_key]
        problems = []
        warnings = []
        valid = []
        for s in scopes:
            if not valid_scope_entry(s):
                problems.append(f"invalid Scope entry '{s}'")
                continue
            valid.append(s)
            host_base = host if host is not None else root_p.parent
            inside = True
            try:
                (host_base / s).resolve().relative_to(host_base.resolve())
            except ValueError:
                inside = False
            if not inside:
                problems.append(f"Scope path escapes host root: '{s}'")
            elif not (host_base / s).exists():
                problems.append(f"Scope path missing: {s}")
        if valid and vc and host is not None:
            rc, _ = git_out(host, ["cat-file", "-e", f"{vc}^{{commit}}"])
            if rc != 0:
                warnings.append(f"verified commit unreachable: {vc[:12]}")
            else:
                rc, log_out = git_out(host, ["log", "--format=%h", f"{vc}..HEAD", "--"] + valid)
                if rc == 0 and log_out:
                    shas = log_out.splitlines()
                    rc2, files_out = git_out(host, ["log", "--format=", "--name-only", f"{vc}..HEAD", "--"] + valid)
                    files = []
                    if rc2 == 0:
                        for f in files_out.splitlines():
                            if f and f not in files:
                                files.append(f)
                    detail = f"{len(shas)} commit(s), latest {shas[0]}"
                    if files:
                        detail += ", files: " + ", ".join(files[:3])
                    problems.append(f"scope changed since {vc[:12]} ({detail})")
        out = (problems, warnings)
        scope_cache[cache_key] = out
        return out

    records = []
    by_base = {}
    for base in sorted(raw_records):
        rec = raw_records[base]
        reasons = []
        warnings = []
        status = rec["status"]
        if status in ("superseded", "retracted"):
            effective = status
            if status == "retracted" and rec["fields"].get("retracted"):
                reasons.append("Retracted: " + rec["fields"]["retracted"])
            if status == "superseded" and not rec["replacement_refs"]:
                reasons.append("superseded without replacement link")
        elif status == "unverified" or status not in STATUS_VALUES:
            effective = "unverified"
            if not status:
                reasons.append("missing Status")
            elif status != "unverified":
                reasons.append(f"unknown Status '{status}'")
            else:
                reasons.append("Status unverified")
        else:
            effective = "active"
            if not valid_date(rec["last_verified"]):
                effective = "unverified"
                reasons.append("Status active without valid Last verified")
            else:
                s_problems, s_warnings = scope_problems(rec["scopes"], rec["verified_commit"])
                warnings.extend(s_warnings)
                if s_problems:
                    effective = "stale"
                    reasons.extend(s_problems)

        for field_name, label in (("supersedes", "Supersedes"), ("superseded_by", "Superseded by")):
            for ref in rec[field_name]:
                if ref == base:
                    reasons.append(f"self {label} link")
                elif ref not in raw_records:
                    reasons.append(f"broken {label} target notes/{ref}")
        if base in cycle_nodes:
            reasons.append("supersession cycle detected")
            if effective == "active":
                effective = "contested"

        rec["effective"] = effective
        rec["admit"] = effective == "active"
        rec["reasons"] = reasons
        rec["warnings"] = warnings
        rec["head_sha"] = head_sha
        records.append(rec)
        by_base[base] = rec

    topic_groups = {}
    for rec in records:
        if rec["admit"] and rec["topic"]:
            topic_groups.setdefault(rec["topic"].strip().lower(), []).append(rec["base"])
    for topic_key, members in sorted(topic_groups.items()):
        if len(members) > 1:
            for base in members:
                others = [m for m in members if m != base]
                by_base[base]["admit"] = False
                by_base[base]["effective"] = "contested"
                by_base[base]["reasons"].append(
                    f"Topic '{by_base[base]['topic']}' shared by active notes: {', '.join(others)}"
                )
    return records, by_base


def banner_for(rec):
    eff = rec["effective"]
    decl = rec["status"]
    if eff == "superseded":
        if rec["replacement_refs"]:
            links = ", ".join(f"[notes/{b}]({b})" for b in rec["replacement_refs"])
            return [f"> **SUPERSEDED — do not apply.** Replaced by {links}. Kept for historical audit only."]
        return ["> **SUPERSEDED — do not apply.** Kept for historical audit only."]
    if eff == "retracted":
        retracted = rec["fields"].get("retracted", "")
        suffix = f" ({retracted})" if retracted else ""
        return [f"> **RETRACTED{suffix} — do not apply.** Kept for historical audit only."]
    if decl == "unverified" or (decl == "active" and eff == "unverified"):
        return ["> **UNVERIFIED — not admitted as current fact.** Verify against current code/commits and run `scripts/as.py verify-note` before relying on it."]
    if eff == "stale":
        return [f"> **STALE CANDIDATE — excluded from default index.** Scope changed since Last verified {rec['last_verified']}; re-check and run `scripts/as.py verify-note`."]
    if eff == "contested":
        return [f"> **CONTESTED — excluded from default index.** Unresolved conflict with other note(s) on this topic; resolve with `supersede-note` or `retract-note`."]
    return []


def with_banner(rec, text):
    return apply_banner(text, banner_for(rec))


def table_cell_text(text):
    return text.replace("\\|", "\x1f").replace("|", "\x1f").replace("\x1f", "|")


def rebuild_index(root, dry=False):
    root_p = Path(root)
    notes_md = root_p / "notes.md"
    notes_dir = root_p / "notes"
    if not notes_md.is_file() or not notes_dir.is_dir():
        return False, {"active": 0, "hidden": 0}, []

    records, _ = evaluate(root_p)
    admitted = [r for r in records if r["admit"]]
    def date_num(r):
        c = r["created"] or ""
        return int(c.replace("-", "")) if valid_date(c) else 0

    admitted.sort(key=lambda r: (-date_num(r), r["base"]))
    raw_lines = open(notes_md, "r", encoding="utf-8", newline="").read().replace("\r\n", "\n").splitlines(keepends=True)
    sep_idx = None
    for i, raw in enumerate(raw_lines):
        if re.match(r"^\|[ :|-]+\|\s*$", raw):
            sep_idx = i
            break
    if sep_idx is None:
        die("notes.md: table separator not found; refusing to rebuild")

    rows = []
    for r in admitted:
        topic_cell = cell(r["title"])
        tags_cell = cell(r["tags"])
        cur_cell = cell(r["current"])
        src_cell = cell(r["source"])
        date_cell = cell(r["created"])
        link_cell = f"[notes/{r['base']}](notes/{r['base']})"
        rows.append(f"| {topic_cell} | {tags_cell} | {cur_cell} | {src_cell} | {date_cell} | {link_cell} |\n")

    table_end = sep_idx + 1
    while table_end < len(raw_lines) and raw_lines[table_end].lstrip().startswith("|"):
        table_end += 1
    new_lines = raw_lines[:sep_idx + 1] + rows + raw_lines[table_end:]
    new_text = "".join(new_lines)

    changed_paths = []
    banner_updates = []
    for r in records:
        target_text = with_banner(r, r["text"])
        if target_text != r["text"]:
            banner_updates.append((r["path"], target_text))

    index_changed = new_text != "".join(raw_lines)
    if not dry:
        for p, content in banner_updates:
            atomic_write(p, content)
            changed_paths.append(p.relative_to(root_p).as_posix())
        if index_changed:
            atomic_write(notes_md, new_text)
            changed_paths.append("notes.md")

    hidden = {}
    for r in records:
        if not r["admit"]:
            hidden[r["effective"]] = hidden.get(r["effective"], 0) + 1
    summary = {"active": len(admitted), "hidden": sum(hidden.values()), "by_status": hidden}
    return index_changed or bool(banner_updates), summary, changed_paths


def migrate_notes(root, dry=False):
    root_p = Path(root)
    notes_dir = root_p / "notes"
    if not notes_dir.is_dir():
        return 0, []

    overrides = {}
    bases = []
    for path in sorted(notes_dir.glob("*.md")):
        if not path.is_file():
            continue
        base = path.name
        bases.append(base)
        text = open(path, "r", encoding="utf-8", newline="").read().replace("\r\n", "\n")
        fields = parse_fields(text)
        updates = {}
        changed_keys = []
        if not fields.get("status"):
            updates["status"] = "unverified"
            changed_keys.append("Status")
        conclusion = conclusion_line(text)
        if "current" not in fields and conclusion:
            updates["current"] = conclusion
            changed_keys.append("Current")
        elif not fields.get("current") and conclusion:
            updates["current"] = conclusion
            changed_keys.append("Current")
        new_text = set_fields(text, updates) if updates else text
        overrides[base] = (new_text, changed_keys)

    _, by_base = evaluate(root_p, {b: v[0] for b, v in overrides.items()})
    changed = 0
    changed_paths = []
    for base in bases:
        new_text, changed_keys = overrides[base]
        final_text = with_banner(by_base[base], new_text)
        orig = open(notes_dir / base, "r", encoding="utf-8", newline="").read().replace("\r\n", "\n")
        if final_text != orig:
            changed += 1
            rel = f"notes/{base}"
            print(("DRY-RUN " if dry else "CHANGED ") + rel)
            changed_paths.append(rel)
            if not dry:
                atomic_write(notes_dir / base, final_text)
    return changed, changed_paths


def resolve_note_arg(root, arg):
    raw = (arg or "").strip()
    if not raw:
        die("empty note path")
    p = Path(raw)
    if p.is_absolute() or ".." in p.parts:
        die(f"note path must stay inside notes/: {arg}")
    s = str(p).replace("\\", "/")
    if s.startswith("./"):
        s = s[2:]
    if s.startswith("notes/"):
        s = s[len("notes/"):]
    if "/" in s or s.startswith(".") or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", s):
        die(f"invalid note filename: {arg}")
    if not s.endswith(".md"):
        s += ".md"
    path = Path(root) / "notes" / s
    if not path.is_file():
        die(f"note not found: notes/{s}")
    return s, path


def note_ref(base):
    return f"notes/{base}"


def slugify(title):
    slug = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
    slug = re.sub(r"-{2,}", "-", slug)[:60].strip("-")
    if not slug:
        slug = "note-" + hashlib.sha256(title.encode("utf-8")).hexdigest()[:8]
    return slug


def require_notes_module(root):
    root_p = Path(root)
    if not (root_p / "notes.md").is_file():
        die("notes module is unavailable (light workspace or missing notes.md) — run /agentspace-update to expand the full workspace")


def cycle_reachable(edges, start, target):
    seen = {start}
    stack = [start]
    while stack:
        cur = stack.pop()
        if cur == target and cur != start:
            return True
        for nxt in edges.get(cur, ()):
            if nxt not in seen:
                seen.add(nxt)
                stack.append(nxt)
    return False


def supersede_pair_writes(root, old_base, new_base):
    _, by_base = evaluate(root)
    if old_base not in by_base or new_base not in by_base:
        die("supersede target notes must exist")
    old_rec = by_base[old_base]
    new_rec = by_base[new_base]
    edges = {}
    for b, r in by_base.items():
        outs = set(r["superseded_by"])
        for ob, orc in by_base.items():
            if b in orc["supersedes"]:
                outs.add(ob)
        edges[b] = outs
    if cycle_reachable(edges, new_base, old_base):
        die(f"supersession cycle refused: {old_base} and {new_base} would form a loop")
    if new_rec["status"] in ("superseded", "retracted"):
        die(f"--by note notes/{new_base} is Status {new_rec['status']}; choose a live replacement note")

    new_sup = note_ref(new_base)
    old_text = set_fields(old_rec["text"], {"status": "superseded", "superseded by": new_sup})
    old_path = Path(root) / "notes" / old_base
    old_text = apply_banner(old_text, [f"> **SUPERSEDED — do not apply.** Replaced by [notes/{new_base}]({new_base}). Kept for historical audit only."])
    atomic_write(old_path, old_text)

    merged_bases = []
    for x in list(new_rec["supersedes"]) + [old_base]:
        b = os.path.basename(x)
        if b not in merged_bases:
            merged_bases.append(b)
    sup_val = ", ".join(note_ref(b) for b in merged_bases)
    new_text = set_fields(new_rec["text"], {"supersedes": sup_val})
    atomic_write(Path(root) / "notes" / new_base, new_text)


def check_topic_available(root, topic, exclude_bases=()):
    topic = (topic or "").strip()
    if not topic:
        return
    _, by_base = evaluate(root)
    conflicts = []
    for b, r in by_base.items():
        if b in exclude_bases:
            continue
        if r["admit"] and r["topic"].strip().lower() == topic.lower():
            conflicts.append(b)
    if conflicts:
        refs = ", ".join(f"notes/{b}" for b in conflicts)
        die(f"Topic '{topic}' already held by active note(s): {refs}; pass --supersedes <note> to replace them explicitly or choose another Topic")


def verb_new_note_data(root, opts):
    require_notes_module(root)
    title = one_line(opts.get("title", ""))
    current = one_line(opts.get("current", ""))
    if not title or not current:
        die("new-note requires <title> and a non-empty --current one-line conclusion")
    source = normalize_source(opts.get("source", ""))
    if not source:
        die("--source must name plan:NNNN or iteration_NNNN")
    status = (opts.get("status") or "active").strip().lower()
    if status not in ("active", "unverified"):
        die("--status must be active or unverified")
    slug = opts.get("slug") or slugify(title)
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,59}", slug):
        die("invalid --slug (use lowercase letters, digits and hyphens, max 60 chars)")
    base = slug + ".md"
    target = Path(root) / "notes" / base
    if target.exists():
        die(f"note already exists: notes/{base}")

    sup_refs = []
    for ref in opts.get("supersedes", []):
        sb, _ = resolve_note_arg(root, ref)
        if sb not in sup_refs:
            sup_refs.append(sb)

    topic = one_line(opts.get("topic", ""))
    tags_disp, _ = parse_tags_value(opts.get("tags", ""))
    if opts.get("tags") and not all(TAG_RE.fullmatch(t) for t in tags_disp.split(", ") if t):
        die("Tags must be lowercase ASCII slash-separated segments separated by commas (e.g. performance/io, caching)")
    scope_items = split_csv(opts.get("scope", ""))
    for s in scope_items:
        if not valid_scope_entry(s):
            die(f"invalid Scope entry (host-relative path without '..'): {s}")
    scope_val = ", ".join(scope_items)

    if status == "active":
        check_topic_available(root, topic, exclude_bases=sup_refs)

    tpl_path = Path(root) / "templates" / "note.md"
    if not tpl_path.is_file():
        die("templates/note.md missing")
    text = tpl_path.read_text(encoding="utf-8").replace("{{TITLE}}", title).replace("{{DATE}}", today())
    lv = today() if status == "active" else ""
    vc = host_head_sha(root) if status == "active" else ""
    updates = {
        "created": today(),
        "tags": tags_disp,
        "source": source,
        "status": status,
        "last verified": lv,
        "verified commit": vc,
        "scope": scope_val,
        "topic": topic,
        "supersedes": ", ".join(note_ref(sb) for sb in sup_refs),
        "superseded by": "",
        "current": current,
    }
    text = set_fields(text, updates)
    details = []
    detail_opt = one_line(opts.get("details", ""))
    details.append(detail_opt if detail_opt else f"Applicability and rationale recorded from {source} on {today()}; verify before applying once Scope or environment changes.")
    if source.startswith("iteration_"):
        iid = source.split("_", 1)[1]
        details.append(f"- Source iteration: [iteration_{iid}/readme.md](../iterations/iteration_{iid}/readme.md)")
    else:
        details.append(f"- Source plan: {source}")
    text = replace_section(text, "Conclusion", [current])
    text = replace_section(text, "Details", details)
    atomic_write(target, text)

    for sb in sup_refs:
        supersede_pair_writes(root, sb, base)
    # ensure new note survives supersede_pair_writes updates intact (it may update new's Supersedes)
    _, _, changed_paths = rebuild_index(root, dry=False)
    rel_note = f"notes/{base}"
    paths = list(dict.fromkeys([rel_note] + list(changed_paths)))
    return base, status, paths


def verb_verify_note_data(root, note_arg, opts):
    require_notes_module(root)
    base, path = resolve_note_arg(root, note_arg)
    text = path.read_text(encoding="utf-8")
    fields = parse_fields(text)
    cur_topic = one_line(opts["topic"]) if opts.get("topic") is not None else fields.get("topic", "")

    sup_refs = []
    for ref in opts.get("supersedes", []):
        sb, _ = resolve_note_arg(root, ref)
        if sb != base and sb not in sup_refs:
            sup_refs.append(sb)

    if opts.get("tags"):
        tags_disp, _ = parse_tags_value(opts.get("tags", ""))
        if not tags_disp or not all(TAG_RE.fullmatch(t) for t in tags_disp.split(", ") if t):
            die("Tags must be lowercase ASCII slash-separated segments separated by commas")
    else:
        tags_disp = None

    scope_val = None
    if opts.get("scope") is not None:
        items = split_csv(opts.get("scope", ""))
        for s in items:
            if not valid_scope_entry(s):
                die(f"invalid Scope entry (host-relative path without '..'): {s}")
        scope_val = ", ".join(items)

    check_topic_available(root, cur_topic, exclude_bases=[base] + sup_refs)

    updates = {
        "status": "active",
        "last verified": today(),
        "verified commit": host_head_sha(root),
    }
    if opts.get("current"):
        updates["current"] = one_line(opts["current"])
    if opts.get("topic") is not None:
        updates["topic"] = cur_topic
    if scope_val is not None:
        updates["scope"] = scope_val
    if tags_disp is not None:
        updates["tags"] = tags_disp
    if sup_refs:
        merged = extract_note_refs(fields.get("supersedes", "")) + [note_ref(sb) for sb in sup_refs]
        merged_names = []
        for m in merged:
            b = os.path.basename(m)
            if b not in merged_names:
                merged_names.append(b)
        updates["supersedes"] = ", ".join(note_ref(b) for b in merged_names)
    updates["superseded by"] = ""

    text = set_fields(text, updates)
    if opts.get("current"):
        text = replace_section(text, "Conclusion", [one_line(opts["current"])])
    text = apply_banner(text, [])
    atomic_write(path, text)
    for sb in sup_refs:
        supersede_pair_writes(root, sb, base)
    _, _, changed_paths = rebuild_index(root, dry=False)
    paths = list(dict.fromkeys([f"notes/{base}"] + list(changed_paths)))
    return base, paths


def verb_supersede_data(root, old_arg, new_arg):
    require_notes_module(root)
    old_base, old_path = resolve_note_arg(root, old_arg)
    new_base, new_path = resolve_note_arg(root, new_arg)
    if old_base == new_base:
        die("supersede-note refuses self-supersession (old and new note are the same file)")
    supersede_pair_writes(root, old_base, new_base)
    _, _, changed_paths = rebuild_index(root, dry=False)
    paths = list(dict.fromkeys([f"notes/{old_base}", f"notes/{new_base}"] + list(changed_paths)))
    return paths


def verb_retract_data(root, note_arg, reason):
    require_notes_module(root)
    base, path = resolve_note_arg(root, note_arg)
    reason_clean = one_line(reason)
    if not reason_clean:
        die("retract-note requires a non-empty --reason with evidence")
    text = path.read_text(encoding="utf-8")
    text = set_fields(text, {"status": "retracted", "retracted": f"{today()} — {reason_clean}"})
    text = apply_banner(text, [f"> **RETRACTED — do not apply.** Retracted {today()}: {reason_clean}. Kept for historical audit only."])
    atomic_write(path, text)
    _, _, changed_paths = rebuild_index(root, dry=False)
    paths = list(dict.fromkeys([f"notes/{base}"] + list(changed_paths)))
    return base, paths


def tokenize(text):
    text = (text or "").lower()
    tokens = []
    for m in re.finditer(r"[a-z0-9_]+|[\u4e00-\u9fff]+", text):
        tok = m.group(0)
        if tok[0].isascii():
            tokens.append(tok)
        else:
            if len(tok) == 1:
                tokens.append(tok)
            else:
                for i in range(len(tok) - 1):
                    tokens.append(tok[i:i + 2])
                tokens.append(tok)
    return tokens


def pure_python_bm25(q_terms, docs_fields, weights=(6.0, 4.0, 5.0, 1.0)):
    n_docs = len(docs_fields)
    doc_freq = {t: 0 for t in q_terms}
    per_field_tf = []
    for df in docs_fields:
        tf_fields = []
        for field_tokens in df:
            tf = {}
            for tok in field_tokens:
                if tok in doc_freq:
                    tf[tok] = tf.get(tok, 0) + 1
            for t in tf:
                doc_freq[t] += 1
            tf_fields.append(tf)
        per_field_tf.append(tf_fields)
    avg_len = []
    for fi in range(4):
        lengths = [sum(1 for tok in df[fi] if tok) for df in docs_fields]
        avg_len.append((sum(lengths) / n_docs) if n_docs and sum(lengths) > 0 else 1.0)
    k1, b = 1.5, 0.75
    scores = [0.0] * n_docs
    for di in range(n_docs):
        matched = False
        s = 0.0
        for t in q_terms:
            dft = doc_freq.get(t, 0)
            if dft == 0:
                continue
            idf = math.log(1.0 + (n_docs - dft + 0.5) / (dft + 0.5))
            for fi in range(4):
                f = per_field_tf[di][fi].get(t, 0)
                if f == 0:
                    continue
                matched = True
                dlen = max(1, len(docs_fields[di][fi]))
                denom = f + k1 * (1 - b + b * dlen / avg_len[fi])
                s += weights[fi] * idf * (f * (k1 + 1)) / denom
        if matched:
            scores[di] = s
    return scores


def recall(root, query, limit=5, include_unverified=False, include_archived=False):
    require_notes_module(root)
    q_terms = list(dict.fromkeys(tokenize(query)))
    if not q_terms:
        die("recall query has no searchable tokens (use letters, digits or Chinese words)")
    records, _ = evaluate(root)
    pool = []
    for r in records:
        eff = r["effective"]
        if eff == "active":
            pool.append(r)
        elif eff in ("unverified", "contested", "stale") and (include_unverified or include_archived):
            pool.append(r)
        elif eff in ("superseded", "retracted") and include_archived:
            pool.append(r)

    docs_fields = [
        (tokenize(r["title"]), tokenize(r["topic"] + " " + r["tags"]), tokenize(r["current"]), tokenize(r["body"]))
        for r in pool
    ]
    scores = []
    used_fts5 = os.environ.get("AGENTSPACE_DISABLE_FTS5", "") != "1"
    if pool and used_fts5:
        try:
            conn = sqlite3.connect(":memory:")
            try:
                conn.execute("CREATE VIRTUAL TABLE docs USING fts5(title, tags, cur, body, tokenize='unicode61')")
                for idx, (r, df) in enumerate(zip(pool, docs_fields)):
                    conn.execute("INSERT INTO docs(rowid, title, tags, cur, body) VALUES (?,?,?,?,?)",
                                 (idx, " ".join(df[0]), " ".join(df[1]), " ".join(df[2]), " ".join(df[3])))
                match_q = " OR ".join('"' + t.replace('"', '""') + '"' for t in q_terms)
                cur = conn.execute("SELECT rowid, bm25(docs, 6.0, 4.0, 5.0, 1.0) FROM docs WHERE docs MATCH ?", (match_q,))
                raw_scores = [0.0] * len(pool)
                for rowid, rank in cur.fetchall():
                    raw_scores[rowid] = max(0.0, -float(rank))
                scores = raw_scores
                used_fts5 = True
            finally:
                conn.close()
        except sqlite3.Error:
            scores = []
            used_fts5 = False
    if pool and not scores:
        scores = pure_python_bm25(q_terms, docs_fields)
        used_fts5 = False

    ql = query.lower().strip()
    scored = []
    mixed_pool = any(not r["admit"] for r in pool)
    for r, s in zip(pool, scores):
        s = float(s)
        if s <= 0:
            continue
        if mixed_pool and r["admit"]:
            s *= 1.5
        if ql and len(ql) >= 2:
            if ql in r["current"].lower():
                s += 2.0
            if ql in r["title"].lower():
                s += 3.0
        scored.append((s, r))
    scored.sort(key=lambda item: (-item[0], item[1]["base"]))
    hits = scored[:max(1, int(limit))]
    results = []
    for s, r in hits:
        results.append({
            "file": r["rel"],
            "title": r["title"],
            "current": r["current"],
            "status": r["effective"],
            "declared_status": r["status"],
            "admit": r["admit"],
            "last_verified": r["last_verified"],
            "verified_commit": r["verified_commit"],
            "source": r["source"],
            "topic": r["topic"],
            "superseded_by": [note_ref(os.path.basename(b)) for b in r["replacement_refs"]],
            "reasons": list(r["reasons"]),
            "score": round(s, 4),
        })
    return results, used_fts5, sum(1 for r in records if r["admit"])


def list_note_dicts(root):
    records, _ = evaluate(root)
    out = []
    for r in records:
        out.append({
            "file": r["rel"], "title": r["title"], "status": r["status"], "effective": r["effective"],
            "admit": r["admit"], "current": r["current"], "last_verified": r["last_verified"],
            "verified_commit": r["verified_commit"], "topic": r["topic"], "source": r["source"],
            "scopes": list(r["scopes"]), "supersedes": [note_ref(os.path.basename(x)) for x in r["supersedes"]],
            "superseded_by": [note_ref(os.path.basename(x)) for x in r["replacement_refs"]],
            "reasons": list(r["reasons"]), "warnings": list(r["warnings"]),
        })
    return out


def check_notes_lines(root):
    notes_md = Path(root) / "notes.md"
    rows = {}
    if notes_md.is_file():
        try:
            lines = open(notes_md, "r", encoding="utf-8", errors="replace").read().splitlines()
        except OSError:
            lines = []
        for line in lines:
            if not line.startswith("| ") or line.startswith("| ---"):
                continue
            parts = re.split(r"(?<!\\)\|", line.rstrip("\n"))
            if len(parts) < 7:
                continue
            m = re.search(r"notes/([^)\]\s]+?\.md)", parts[6])
            if m:
                rows[m.group(1)] = parts[3].strip().replace("\\|", "|")

    records, by_base = evaluate(root)
    for rec in records:
        base = rec["base"]
        fields = rec["fields"]
        if not rec["status"]:
            print(f"notes/{base}: missing > Status: — run notes-migrate.sh (defaults to unverified)")
        if not fields.get("current"):
            print(f"notes/{base}: missing > Current: — run notes-migrate.sh")
        tags_raw = fields.get("tags", "")
        if tags_raw and not all(TAG_RE.fullmatch(t) for t in tags_raw.split(",") if t.strip()):
            print(f"notes/{base}: Tags should be lowercase ASCII slash-separated, comma-separated tags")
        for reason in rec["reasons"]:
            if reason.startswith("broken ") or reason.startswith("self "):
                print(f"notes/{base}: {reason}")
        if rec["status"] == "active" and rec["effective"] == "unverified":
            print(f"notes/{base}: Status active without Last verified — excluded from default index until verify-note")
        elif rec["effective"] == "stale":
            first = next((r for r in rec["reasons"] if not r.startswith(("broken ", "self "))), "scope changed")
            print(f"notes/{base}: stale ({first}) — re-check and run scripts/as.py verify-note")
        elif rec["effective"] == "contested":
            detail = next((r for r in rec["reasons"] if "Topic" in r or "cycle" in r), "conflict")
            print(f"notes/{base}: contested ({detail}) — resolve via supersede-note or retract-note")

        if rec["admit"]:
            if base not in rows:
                print(f"notes/{base}: no row in notes.md (active) — run refresh-note-index.sh")
            elif rec["current"] and rows[base] != rec["current"]:
                print(f"notes.md: Takeaway for {base} differs from Current — run refresh-note-index.sh")
        elif base in rows:
            print(f"notes/{base}: notes.md lists non-active note ({rec['effective']}) — run refresh-note-index.sh")


def _main_cli():
    sys.dont_write_bytecode = True
    if len(sys.argv) != 3 or sys.argv[1] not in ("active-basenames", "check-notes"):
        sys.stderr.write("usage: note_lib.py <active-basenames|check-notes> <root>\n")
        return 2
    root, mode = sys.argv[2], sys.argv[1]
    if mode == "active-basenames":
        records, _ = evaluate(root)
        for r in records:
            if r["admit"]:
                print(r["base"])
    else:
        check_notes_lines(root)
    return 0


if __name__ == "__main__":
    sys.exit(_main_cli())
