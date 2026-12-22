#!/usr/bin/env python3
import datetime as dt
import hashlib
import json
import os
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True


def read_text(path):
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


def write_atomic(path, text):
    path = Path(path)
    mode = path.stat().st_mode & 0o777 if path.exists() else 0o644
    temp = path.with_name(path.name + ".tmp")
    with open(temp, "w", encoding="utf-8", newline="") as handle:
        handle.write(text)
    os.chmod(temp, mode)
    os.replace(temp, path)


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_frontmatter(text, label, errors):
    match = re.match(r"^---\n(.*?)\n---\n?", text, re.S)
    if not match:
        errors.append(f"{label}: missing YAML-style frontmatter")
        return {}, text
    values = {}
    for raw in match.group(1).splitlines():
        line = raw.strip()
        if not line:
            continue
        if ":" not in line:
            errors.append(f"{label}: malformed frontmatter line: {raw}")
            continue
        key, value = line.split(":", 1)
        key = key.strip()
        value = value.strip()
        if key in values:
            errors.append(f"{label}: duplicate frontmatter key: {key}")
        if not key or not value:
            errors.append(f"{label}: empty frontmatter key or value: {raw}")
        values[key] = value
    return values, text[match.end():]


def check_frontmatter_keys(label, values, expected, errors):
    if set(values) != set(expected):
        missing = sorted(set(expected) - set(values))
        extra = sorted(set(values) - set(expected))
        parts = []
        if missing:
            parts.append("missing " + ", ".join(missing))
        if extra:
            parts.append("unexpected " + ", ".join(extra))
        errors.append(f"{label}: frontmatter keys invalid ({'; '.join(parts)})")


def parse_date(value, label, field, errors):
    try:
        dt.date.fromisoformat(value)
        return True
    except Exception:
        errors.append(f"{label}: {field} must be an ISO date (YYYY-MM-DD)")
        return False


def strip_comments(text):
    return re.sub(r"<!--.*?-->", "", text, flags=re.S)


def extract_h2(text):
    sections = []
    current = None
    fence = None
    for line in text.splitlines(keepends=True):
        stripped = line.lstrip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            marker = stripped[:3]
            if fence is None:
                fence = marker
            elif fence == marker:
                fence = None
        if fence is None and line.startswith("## "):
            title = line[3:].rstrip("\r\n").strip()
            current = [title, []]
            sections.append(current)
        elif current is not None:
            current[1].append(line)
    return [(title, "".join(lines)) for title, lines in sections]


def extract_h3(text):
    sections = []
    current = None
    fence = None
    for line in text.splitlines(keepends=True):
        stripped = line.lstrip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            marker = stripped[:3]
            if fence is None:
                fence = marker
            elif fence == marker:
                fence = None
        if fence is None and line.startswith("### "):
            title = line[4:].rstrip("\r\n").strip()
            current = [title, []]
            sections.append(current)
        elif current is not None:
            current[1].append(line)
    return [(title, "".join(lines)) for title, lines in sections]


def section_mapping(label, text, expected, errors):
    found = extract_h2(text)
    titles = [title for title, _ in found]
    if titles != expected:
        missing = [name for name in expected if name not in titles]
        extra = [name for name in titles if name not in expected]
        duplicates = sorted({name for name in titles if titles.count(name) > 1})
        details = []
        if missing:
            details.append("missing " + ", ".join(missing))
        if extra:
            details.append("unexpected " + ", ".join(extra))
        if duplicates:
            details.append("duplicate " + ", ".join(duplicates))
        if not details:
            details.append("wrong order")
        errors.append(f"{label}: sections invalid ({'; '.join(details)})")
    return {title: body for title, body in found}


def meaningful_lines(text):
    lines = []
    for raw in strip_comments(text).splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("#"):
            continue
        if re.match(r"^\|?[ :|-]+\|?$", line):
            continue
        lines.append(line)
    return lines


def has_content(text):
    return bool(meaningful_lines(text))


def normalized_words(text):
    value = strip_comments(text)
    value = re.sub(r"^[ \t]*[-*+][ \t]+", "", value, flags=re.M)
    value = re.sub(r"[.]+", "", value)
    return " ".join(value.split()).strip().lower()


def is_none_text(text):
    return normalized_words(text) == "none"


def is_pending_text(text):
    return normalized_words(text) in {"pending", "not started", "in progress"}


def find_placeholders(text):
    clean = strip_comments(text)
    # TODO/TBD are markers only when uppercase; words like lowercase "todo" are ordinary prose.
    found = []
    for pattern in (r"\{\{[^}]+\}\}", r"\[\s*NEEDS CLARIFICATION[^\]]*\]"):
        found.extend(re.findall(pattern, clean, flags=re.I))
    for pattern in (r"\bTODO\b", r"\bTBD\b"):
        found.extend(re.findall(pattern, clean))
    return found


def split_row(line):
    sentinel = "\x1f"
    value = line.strip().replace(r"\|", sentinel)
    if value.startswith("|"):
        value = value[1:]
    if value.endswith("|"):
        value = value[:-1]
    cells = [cell.replace(sentinel, "|").strip() for cell in value.split("|")]
    return cells


def normalize_cell(value):
    return " ".join(value.split())


def parse_table(section, expected_header, label, errors, allow_empty=False):
    clean = strip_comments(section)
    blocks = []
    current = []
    for raw in clean.splitlines():
        if raw.lstrip().startswith("|"):
            current.append(raw)
        elif current:
            blocks.append(current)
            current = []
    if current:
        blocks.append(current)
    if not blocks:
        errors.append(f"{label}: required table missing")
        return []
    if len(blocks) > 1:
        errors.append(f"{label}: expected one table, found {len(blocks)}")
    block = blocks[0]
    header = [normalize_cell(cell) for cell in split_row(block[0])]
    expected = [normalize_cell(cell) for cell in expected_header]
    if header != expected:
        errors.append(f"{label}: table header must be | " + " | ".join(expected) + " |")
        return []
    if len(block) < 2:
        errors.append(f"{label}: table separator missing")
        return []
    sep = split_row(block[1])
    if len(sep) != len(expected) or any(not re.match(r"^:?-{3,}:?$", cell) for cell in sep):
        errors.append(f"{label}: malformed table separator")
        return []
    rows = []
    for index, raw in enumerate(block[2:], start=3):
        cells = [normalize_cell(cell) for cell in split_row(raw)]
        if len(cells) != len(expected):
            errors.append(f"{label}: table row {index} has {len(cells)} cells, expected {len(expected)}")
            continue
        rows.append(cells)
    if not rows and not allow_empty:
        errors.append(f"{label}: table needs at least one data row")
    return rows


def check_duplicates(ids, label, errors):
    seen = set()
    for value in ids:
        if value in seen:
            errors.append(f"{label}: duplicate id {value}")
        seen.add(value)
    return seen


def read_document(path, expected_keys, errors):
    label = path.name
    if not path.is_file():
        errors.append(f"{label}: file missing")
        return None, None, None
    text = read_text(path)
    values, body = parse_frontmatter(text, label, errors)
    check_frontmatter_keys(label, values, expected_keys, errors)
    return values, body, text


def validate_contract(path, schema, plan_id, errors):
    label = "plan.md"
    values, body, text = read_document(path, ["schema", "kind", "id", "created"], errors)
    if values is None:
        return None, []
    if values.get("schema") != "agentspace.plan/v2":
        errors.append(f"{label}: schema must be agentspace.plan/v2")
    if values.get("id") != plan_id:
        errors.append(f"{label}: id {values.get('id')!r} does not match package {plan_id}")
    kind = values.get("kind")
    if kind not in schema["kinds"]:
        errors.append(f"{label}: kind must be one of {', '.join(sorted(schema['kinds']))}")
        return None, []
    parse_date(values.get("created", ""), label, "created", errors)
    if not re.search(rf"^# plan:{re.escape(plan_id)}\b", body, flags=re.M):
        errors.append(f"{label}: first-level title must begin with '# plan:{plan_id}'")
    sections = section_mapping(label, body, schema["kinds"][kind]["plan_sections"], errors)
    placeholders = find_placeholders(body)
    if placeholders:
        errors.append(f"{label}: unresolved placeholders: {', '.join(sorted(set(placeholders)))}")
    if re.search(r"^\s*[-*+]\s+\[[ xX]\]", strip_comments(body), flags=re.M):
        errors.append(f"{label}: task checkboxes belong in progress.md, not plan.md")
    for name in schema["kinds"][kind]["plan_sections"]:
        if name not in sections:
            continue
        section = sections[name]
        if name == "Scope":
            subs = dict(extract_h3(section))
            expected_subs = ["In scope", "Out of scope"]
            if list(subs) != expected_subs:
                errors.append(f"{label}: Scope must contain H3 subsections In scope and Out of scope")
            for sub_name in expected_subs:
                if sub_name in subs and not has_content(subs[sub_name]):
                    errors.append(f"{label}: {sub_name} has no content")
        elif name == "Acceptance criteria":
            rows = parse_table(section, schema["tables"]["acceptance"], f"{label} Acceptance criteria", errors)
            if rows:
                ids = [row[0] for row in rows if row[0]]
                check_duplicates(ids, f"{label} Acceptance criteria", errors)
                for row in rows:
                    if not re.match(r"^AC-\d+$", row[0]):
                        errors.append(f"{label}: acceptance id {row[0]!r} must match AC-N")
                    if not row[1] or not row[2]:
                        errors.append(f"{label}: acceptance {row[0] or '?'} needs criterion and verification")
        elif name == "Hypotheses":
            rows = parse_table(section, schema["tables"]["hypotheses"], f"{label} Hypotheses", errors)
            if rows:
                ids = [row[0] for row in rows if row[0]]
                check_duplicates(ids, f"{label} Hypotheses", errors)
                for row in rows:
                    if not re.match(r"^H\d+$", row[0]):
                        errors.append(f"{label}: hypothesis id {row[0]!r} must match H-N")
                    if not row[1] or not row[2]:
                        errors.append(f"{label}: hypothesis {row[0] or '?'} needs statement and falsification")
        elif name == "Decision rules":
            rows = parse_table(section, schema["tables"]["decision_rules"], f"{label} Decision rules", errors)
            for row in rows:
                if not all(row):
                    errors.append(f"{label}: decision-rule rows must fill all columns")
        elif not has_content(section):
            errors.append(f"{label}: section '{name}' has no content")
    ac_ids = []
    if "Acceptance criteria" in sections:
        rows = parse_table(sections["Acceptance criteria"], schema["tables"]["acceptance"], f"{label} Acceptance criteria", [])
        ac_ids = [row[0] for row in rows if row[0]]
    return kind, ac_ids


def validate_progress(path, schema, kind, plan_id, ac_ids, phase, final_status, errors, root=None):
    label = "progress.md"
    values, body, text = read_document(path, ["schema", "plan", "status", "updated"], errors)
    if values is None:
        return
    if values.get("schema") != "agentspace.progress/v2":
        errors.append(f"{label}: schema must be agentspace.progress/v2")
    if values.get("plan") != plan_id:
        errors.append(f"{label}: plan {values.get('plan')!r} does not match package {plan_id}")
    if values.get("status") not in schema["statuses"]:
        errors.append(f"{label}: status must be one of {', '.join(schema['statuses'])}")
    parse_date(values.get("updated", ""), label, "updated", errors)
    sections = section_mapping(label, body, schema["kinds"][kind]["progress_sections"], errors)
    if find_placeholders(body):
        errors.append(f"{label}: unresolved placeholders remain")
    ac_set = set(ac_ids)
    if "Current state" in sections and not has_content(sections["Current state"]):
        errors.append(f"{label}: Current state has no content")
    if "Blockers and open questions" in sections and not has_content(sections["Blockers and open questions"]):
        errors.append(f"{label}: Blockers and open questions has no content")
    if "Proposed contract changes" in sections and not has_content(sections["Proposed contract changes"]):
        errors.append(f"{label}: Proposed contract changes has no content")
    if "Related iterations" in sections and not has_content(sections["Related iterations"]):
        errors.append(f"{label}: Related iterations has no content")
    if "Log" in sections:
        dates = re.findall(r"^- (\d{4}-\d{2}-\d{2})\b", strip_comments(sections["Log"]), flags=re.M)
        if not dates:
            errors.append(f"{label}: Log needs at least one '- YYYY-MM-DD ...' entry")
        parsed = []
        for value in dates:
            try:
                parsed.append(dt.date.fromisoformat(value))
            except Exception:
                errors.append(f"{label}: Log date {value!r} is invalid")
        if parsed != sorted(parsed):
            errors.append(f"{label}: Log dates must be nondecreasing")

    if kind == "dev-plan" and "Tasks" in sections:
        tasks = []
        for raw in strip_comments(sections["Tasks"]).splitlines():
            if not re.match(r"^\s*[-*+]\s+\[[ xX]\]", raw):
                continue
            match = re.match(r"^\s*[-*+]\s+\[([ xX])\]\s+(.+?)\s*$", raw)
            if not match:
                errors.append(f"{label}: malformed task checkbox: {raw.strip()}")
                continue
            checked = match.group(1).lower() == "x"
            task_text = match.group(2)
            parsed = re.match(r"^(T\d{2,})\s+(.+)$", task_text)
            if not parsed:
                errors.append(f"{label}: task must start with TNN: {task_text}")
                continue
            refs = re.findall(r"AC-\d+", parsed.group(2))
            if not refs:
                errors.append(f"{label}: task {parsed.group(1)} must reference at least one AC id")
                continue
            unknown = [ref for ref in refs if ref not in ac_set]
            if unknown:
                errors.append(f"{label}: task {parsed.group(1)} references unknown {', '.join(unknown)}")
            tasks.append((parsed.group(1), checked, refs))
        if not tasks:
            errors.append(f"{label}: Tasks needs at least one '- [ ] TNN [AC-N] ...' row")
        check_duplicates([task[0] for task in tasks], f"{label} Tasks", errors)
        referenced = {ref for _, _, refs in tasks for ref in refs}
        missing = sorted(ac_set - referenced)
        if missing:
            errors.append(f"{label}: no task references {', '.join(missing)}")
        if phase == "complete" and final_status == "done" and any(not checked for _, checked, _ in tasks):
            errors.append(f"{label}: done plan still has unchecked tasks")

    if kind == "exp-plan" and "Rounds" in sections:
        allow_rounds_empty = not (phase == "complete" and final_status == "done")
        rows = parse_table(sections["Rounds"], schema["tables"]["rounds"], f"{label} Rounds", errors, allow_empty=allow_rounds_empty)
        round_ids = []
        for row in rows:
            round_id, change, config, result, evidence = row
            if not re.match(r"^R\d+$", round_id):
                errors.append(f"{label}: round id {round_id!r} must match R-N")
            if not change or not config or not result or not evidence:
                errors.append(f"{label}: round {round_id or '?'} must fill every column")
            round_ids.append(round_id)
            if phase == "complete" and final_status == "done":
                if result.lower() == "pending":
                    errors.append(f"{label}: round {round_id} still has pending result")
                if evidence.strip() in {"", "-"}:
                    errors.append(f"{label}: round {round_id} needs evidence before completion")
            for value in (config, evidence):
                for rel in re.findall(r"content/[A-Za-z0-9._/\-]+", value):
                    if phase == "complete" and final_status == "done" and not (path.parent / rel).exists():
                        errors.append(f"{label}: referenced content path does not exist: {rel}")
        check_duplicates(round_ids, f"{label} Rounds", errors)

    if kind == "research-plan" and "Child plans" in sections:
        rows = parse_table(sections["Child plans"], schema["tables"]["child_plans"], f"{label} Child plans", errors, allow_empty=True)
        seen_children = []
        for row in rows:
            cid, ckind, cplan, cstatus, cresult, clink = row
            if not re.fullmatch(r"\d{4,}", cid):
                errors.append(f"{label}: child id {cid!r} must be a 4+ digit plan id")
                continue
            cid_norm = f"{int(cid):04d}"
            seen_children.append(cid_norm)
            if ckind not in ("dev-plan", "exp-plan"):
                errors.append(f"{label}: child {cid} kind must be dev-plan or exp-plan (got {ckind})")
            if cstatus not in schema["statuses"]:
                errors.append(f"{label}: child {cid} has invalid status {cstatus}")
            if not cplan or not cresult or not clink:
                errors.append(f"{label}: child {cid} row must fill Plan, Result and Link columns")
            if phase == "complete" and cstatus not in ("done", "failed", "abandoned"):
                errors.append(f"{label}: parent cannot close while child {cid} has open status {cstatus}")
        check_duplicates(seen_children, f"{label} Child plans", errors)
        if root is not None:
            rsys_path = Path(__file__).resolve().parent
            sys.path.insert(0, str(rsys_path))
            import plan_index
            try:
                _, irows, _ = plan_index.read_index(root)
                expected = {cid: r for cid, r in irows.items() if (r.get("Parent") or "-") == plan_id}
                got = set(seen_children)
                if got != set(expected):
                    errors.append(f"{label}: Child plans ids {sorted(got)} do not match index.md children {sorted(expected)} (run as.py render-plan-view)")
                else:
                    for cid, ckind, cplan, cstatus, cresult, clink in rows:
                        cid_norm = f"{int(cid):04d}"
                        er = expected[cid_norm]
                        if ckind != er.get("Kind") or cstatus != er.get("Status"):
                            errors.append(f"{label}: child {cid_norm} Kind/Status differs from plan/index.md (stale projection — run as.py render-plan-view)")
            except Exception as exc:
                errors.append(f"{label}: could not cross-check Child plans with plan/index.md: {exc}")

    if "Verification" in sections:
        rows = parse_table(sections["Verification"], schema["tables"]["verification"], f"{label} Verification", errors, allow_empty=(phase != "complete"))
        seen = []
        for row in rows:
            ac, check, result, evidence = row
            seen.append(ac)
            if ac not in ac_set:
                errors.append(f"{label}: Verification references unknown {ac!r}")
            if not check:
                errors.append(f"{label}: Verification row {ac or '?'} needs a check")
            if result not in {"pending", "pass", "fail", "n/a"}:
                errors.append(f"{label}: Verification result {result!r} must be pending, pass, fail or n/a")
            if result != "pending" and evidence.strip() in {"", "-"}:
                errors.append(f"{label}: Verification row {ac or '?'} needs evidence for result {result}")
            for rel in re.findall(r"content/[A-Za-z0-9._/\-]+", evidence):
                if phase == "complete" and not (path.parent / rel).exists():
                    errors.append(f"{label}: verification evidence path does not exist: {rel}")
            if phase == "complete" and final_status == "done" and result != "pass":
                errors.append(f"{label}: done plan requires pass for {ac or '?'}")
        check_duplicates(seen, f"{label} Verification", errors)
        missing = sorted(ac_set - set(seen))
        if missing and phase == "complete":
            errors.append(f"{label}: Verification missing {', '.join(missing)}")
        extra = sorted(set(seen) - ac_set)
        if extra:
            errors.append(f"{label}: Verification has unknown {', '.join(extra)}")

    if phase == "complete":
        if "Proposed contract changes" in sections and not is_none_text(sections["Proposed contract changes"]):
            errors.append(f"{label}: Proposed contract changes must be resolved before completion")
        if final_status == "done" and "Blockers and open questions" in sections and not is_none_text(sections["Blockers and open questions"]):
            errors.append(f"{label}: done plan cannot keep open blockers or questions")
        if "Outcome" in sections:
            outcome = sections["Outcome"]
            if not has_content(outcome) or is_pending_text(outcome) or is_none_text(outcome):
                errors.append(f"{label}: Outcome must contain the closing conclusion")
        else:
            errors.append(f"{label}: Outcome section missing")


def validate_content_index(path, schema, plan_id, errors):
    label = "content_index.md"
    values, body, text = read_document(path, ["schema", "plan"], errors)
    if values is None:
        return
    if values.get("schema") != "agentspace.content-index/v2":
        errors.append(f"{label}: schema must be agentspace.content-index/v2")
    if values.get("plan") != plan_id:
        errors.append(f"{label}: plan {values.get('plan')!r} does not match package {plan_id}")
    sections = section_mapping(label, body, schema["content_index_sections"], errors)
    if find_placeholders(body):
        errors.append(f"{label}: unresolved placeholders remain")
    categories = schema["content_categories"]
    category_map = {item["name"]: item for item in categories}
    if "Categories" in sections:
        rows = parse_table(sections["Categories"], schema["tables"]["categories"], f"{label} Categories", errors)
        expected = [[item["name"], item["policy"], item["git"], item["retention"]] for item in categories]
        if rows and rows != expected:
            errors.append(f"{label}: Categories table must exactly match the v2 category policy")
    entries = []
    if "Entries" in sections:
        rows = parse_table(sections["Entries"], schema["tables"]["entries"], f"{label} Entries", errors, allow_empty=True)
        entries = rows
    root = path.parent
    content = root / "content"
    if not content.is_dir() or content.is_symlink():
        errors.append("content/: directory missing or is a symlink")
        return
    expected_names = [item["name"] for item in categories]
    actual_names = sorted(entry.name for entry in content.iterdir())
    if actual_names != sorted(expected_names):
        errors.append("content/: root entries must be exactly the standard category directories")
    for entry in content.iterdir():
        if entry.is_symlink() or not entry.is_dir() or entry.name not in category_map:
            errors.append(f"content/: invalid root entry {entry.name!r}")
    covered = []
    entry_paths = []
    for row in entries:
        path_value, purpose, source, writer, git, status = row
        if not path_value.startswith("content/") or ".." in Path(path_value).parts:
            errors.append(f"{label}: entry path must stay under content/<category>/: {path_value!r}")
            continue
        if path_value.split("/")[1] not in category_map:
            errors.append(f"{label}: entry {path_value!r} uses an unknown category")
            continue
        category = path_value.split("/")[1]
        if not purpose or not source:
            errors.append(f"{label}: entry {path_value!r} needs purpose and source")
        if writer not in {"user", "agent", "script"}:
            errors.append(f"{label}: entry {path_value!r} writer must be user, agent or script")
        if git != category_map[category]["git"]:
            errors.append(f"{label}: entry {path_value!r} Git must be {category_map[category]['git']}")
        if status not in {"active", "superseded", "generated"}:
            errors.append(f"{label}: entry {path_value!r} status must be active, superseded or generated")
        target = root / path_value
        if path_value.endswith("/"):
            if not target.is_dir():
                errors.append(f"{label}: bundle entry does not exist as a directory: {path_value}")
        elif not target.is_file():
            errors.append(f"{label}: file entry does not exist: {path_value}")
        if Path(path_value).name == ".gitkeep":
            errors.append(f"{label}: .gitkeep must not be registered")
        entry_paths.append(path_value)
        covered.append(path_value)
    check_duplicates(entry_paths, f"{label} Entries", errors)
    for category in expected_names:
        category_dir = content / category
        if not category_dir.is_dir() or category_dir.is_symlink():
            continue
        for current_root, _dirs, files in os.walk(category_dir):
            for filename in files:
                if filename in {".gitkeep", ".DS_Store"}:
                    continue
                full = Path(current_root) / filename
                rel = full.relative_to(root).as_posix()
                is_covered = rel in covered or any(
                    item.endswith("/") and rel.startswith(item) for item in covered
                )
                if not is_covered:
                    errors.append(f"{label}: content file is not registered: {rel}")


def validate_optional_doc(path, schema, plan_id, phase, errors):
    name = path.name
    if name == "report.md":
        values, body, text = read_document(path, ["schema", "plan"], errors)
        if values is None:
            return
        expected_schema = schema["optional_docs"]["report.md"]["schema"]
        if values.get("schema") != expected_schema:
            errors.append(f"{name}: schema must be {expected_schema}")
        if values.get("plan") != plan_id:
            errors.append(f"{name}: plan {values.get('plan')!r} does not match package {plan_id}")
        return
    meta = schema["optional_docs"].get(name)
    if not meta or "sections" not in meta:
        return
    values, body, text = read_document(path, ["schema", "plan"], errors)
    if values is None:
        return
    if values.get("schema") != meta["schema"]:
        errors.append(f"{name}: schema must be {meta['schema']}")
    if values.get("plan") != plan_id:
        errors.append(f"{name}: plan {values.get('plan')!r} does not match package {plan_id}")
    sections = section_mapping(name, body, meta["sections"], errors)
    if phase == "complete":
        if find_placeholders(body):
            errors.append(f"{name}: unresolved placeholders remain")
        for title in meta["sections"]:
            if title in sections and not has_content(sections[title]):
                errors.append(f"{name}: section '{title}' has no content")
    if name == "revisions.md":
        entries = re.findall(r"^###\s+(R\d+)\b", body, flags=re.M)
        if not entries:
            errors.append(f"{name}: Revisions needs at least one R-N entry")
        check_duplicates(entries, f"{name} Revisions", errors)


def validate_report(path, schema, kind, plan_id, phase, errors):
    values, body, text = read_document(path, ["schema", "plan"], errors)
    if values is None:
        return
    if values.get("schema") != "agentspace.report/v2":
        errors.append("report.md: schema must be agentspace.report/v2")
    if values.get("plan") != plan_id:
        errors.append(f"report.md: plan {values.get('plan')!r} does not match package {plan_id}")
    sections = section_mapping("report.md", body, schema["kinds"][kind]["report_sections"], errors)
    if phase == "complete":
        if find_placeholders(body):
            errors.append("report.md: unresolved placeholders remain")
        for title in schema["kinds"][kind]["report_sections"]:
            if title in sections and not has_content(sections[title]):
                errors.append(f"report.md: section '{title}' has no content")


def validate_package(root, plan_dir, phase=None, final_status=None):
    errors = []
    schema = json.loads(read_text(root / "templates" / "plan-schema.json"))
    plan_dir = Path(plan_dir)
    if not plan_dir.is_dir() or plan_dir.is_symlink():
        return [f"plan package missing or is a symlink: {plan_dir}"]
    match = re.match(r"^(\d{4,})-[a-z0-9]+(?:-[a-z0-9]+)*$", plan_dir.name)
    if not match:
        errors.append(f"package name must be NNNN-slug: {plan_dir.name}")
        plan_id = "0000"
    else:
        plan_id = match.group(1)
    allowed_root = set(schema["allowed_root_markdown"])
    for entry in plan_dir.iterdir():
        if entry.name == "content":
            continue
        if not entry.is_file() or entry.name not in allowed_root:
            errors.append(f"unexpected root entry: {entry.name}")
    for required in ("plan.md", "progress.md", "content_index.md"):
        if not (plan_dir / required).is_file():
            errors.append(f"{required}: required file missing")
    runs_file = plan_dir / "runs.jsonl"
    if runs_file.exists():
        if not runs_file.is_file() or runs_file.is_symlink():
            errors.append("runs.jsonl: must be a regular file")
        else:
            run_statuses = set(schema.get("run_statuses", ["keep", "discard", "crash", "timeout", "invalid"]))
            seen_run_ids = set()
            for lineno, raw in enumerate(read_text(runs_file).splitlines(), 1):
                if not raw.strip():
                    continue
                try:
                    rec = json.loads(raw)
                except Exception:
                    errors.append(f"runs.jsonl: line {lineno} is not valid JSON")
                    continue
                if not isinstance(rec, dict):
                    errors.append(f"runs.jsonl: line {lineno} must be a JSON object")
                    continue
                rid = rec.get("run_id")
                if not isinstance(rid, str) or not re.fullmatch(r"R\d+", rid):
                    errors.append(f"runs.jsonl: line {lineno} run_id must match R-N")
                elif rid in seen_run_ids:
                    errors.append(f"runs.jsonl: duplicate run_id {rid}")
                seen_run_ids.add(rid)
                if rec.get("status") not in run_statuses:
                    errors.append(f"runs.jsonl: line {lineno} invalid status {rec.get('status')!r}")
    kind, ac_ids = validate_contract(plan_dir / "plan.md", schema, plan_id, errors)
    if kind is not None:
        if kind in ("exp-plan", "research-plan") and not (plan_dir / "report.md").is_file():
            errors.append(f"report.md: required for {kind}")
        if (plan_dir / "progress.md").is_file():
            validate_progress(plan_dir / "progress.md", schema, kind, plan_id, ac_ids, phase, final_status, errors, root=root)
        for name in ("design.md", "research.md", "report.md", "revisions.md"):
            path = plan_dir / name
            if path.is_file():
                if name == "report.md":
                    validate_report(path, schema, kind, plan_id, phase, errors)
                else:
                    validate_optional_doc(path, schema, plan_id, phase, errors)
    if (plan_dir / "content_index.md").is_file():
        validate_content_index(plan_dir / "content_index.md", schema, plan_id, errors)
    return errors


def command_validate(args):
    if len(args) not in (2, 3, 4, 5, 6):
        print("usage: plan-check.py validate <root> <plan-dir> [--phase ready|complete] [--status done|failed|abandoned]", file=sys.stderr)
        return 2
    root = Path(args[0])
    plan_dir = Path(args[1])
    phase = None
    final_status = None
    rest = args[2:]
    while rest:
        if rest[0] == "--phase" and len(rest) >= 2:
            phase = rest[1]
            rest = rest[2:]
        elif rest[0] == "--status" and len(rest) >= 2:
            final_status = rest[1]
            rest = rest[2:]
        else:
            print(f"unknown argument: {rest[0]}", file=sys.stderr)
            return 2
    if phase not in (None, "ready", "complete"):
        print("phase must be ready or complete", file=sys.stderr)
        return 2
    if phase == "complete" and final_status not in ("done", "failed", "abandoned"):
        print("complete validation needs --status done|failed|abandoned", file=sys.stderr)
        return 2
    errors = validate_package(root, plan_dir, phase, final_status)
    for error in errors:
        print(error)
    return 1 if errors else 0


def command_hash(args):
    if len(args) != 1:
        print("usage: plan-check.py hash <file>", file=sys.stderr)
        return 2
    print(sha256_file(args[0]))
    return 0


def load_schema(root):
    return json.loads(read_text(Path(root) / "templates" / "plan-schema.json"))


def command_template(args):
    if len(args) != 3:
        print("usage: plan-check.py template <root> <kind> <plan|progress|report>", file=sys.stderr)
        return 2
    schema = load_schema(args[0])
    kind = args[1]
    role = args[2]
    key = {"plan": "plan_template", "progress": "progress_template", "report": "report_template"}.get(role)
    if kind not in schema["kinds"] or key is None:
        print("unknown plan kind or template role", file=sys.stderr)
        return 2
    print(schema["kinds"][kind][key])
    return 0


def command_categories(args):
    if len(args) != 1:
        print("usage: plan-check.py categories <root>", file=sys.stderr)
        return 2
    for item in load_schema(args[0])["content_categories"]:
        print(item["name"])
    return 0


def command_set_progress(args):
    if len(args) != 3:
        print("usage: plan-check.py set-progress <progress.md> <status> <date>", file=sys.stderr)
        return 2
    path = Path(args[0])
    status = args[1]
    date = args[2]
    text = read_text(path)
    match = re.match(r"^---\n(.*?)\n---\n?", text, re.S)
    if not match:
        print("progress.md: frontmatter missing", file=sys.stderr)
        return 1
    lines = match.group(1).splitlines()
    seen_status = seen_date = 0
    updated_lines = []
    for line in lines:
        if line.startswith("status:"):
            updated_lines.append(f"status: {status}")
            seen_status += 1
        elif line.startswith("updated:"):
            updated_lines.append(f"updated: {date}")
            seen_date += 1
        else:
            updated_lines.append(line)
    if seen_status != 1 or seen_date != 1:
        print("progress.md: status and updated fields must each appear once", file=sys.stderr)
        return 1
    new_text = "---\n" + "\n".join(updated_lines) + "\n---\n" + text[match.end():]
    write_atomic(path, new_text)
    return 0


def command_replace_section(args):
    if len(args) != 4:
        print("usage: plan-check.py replace-section <input> <output> <heading> <content-file>", file=sys.stderr)
        return 2
    source = Path(args[0])
    output = Path(args[1])
    heading = args[2].strip()
    replacement = read_text(args[3]).rstrip("\r\n")
    if re.search(r"^## ", replacement, flags=re.M):
        print("replacement content must not contain H2 headings", file=sys.stderr)
        return 1
    text = read_text(source)
    lines = text.splitlines(keepends=True)
    starts = []
    fence = None
    for index, line in enumerate(lines):
        stripped = line.lstrip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            marker = stripped[:3]
            if fence is None:
                fence = marker
            elif fence == marker:
                fence = None
        if fence is None and line.startswith("## ") and line[3:].rstrip("\r\n").strip() == heading:
            starts.append(index)
    if len(starts) != 1:
        print(f"heading '## {heading}' must occur exactly once", file=sys.stderr)
        return 1
    start = starts[0]
    end = len(lines)
    fence = None
    for index in range(start + 1, len(lines)):
        stripped = lines[index].lstrip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            marker = stripped[:3]
            if fence is None:
                fence = marker
            elif fence == marker:
                fence = None
        if fence is None and lines[index].startswith("## "):
            end = index
            break
    block = [f"## {heading}\n", "\n"]
    if replacement:
        block.append(replacement + "\n")
        block.append("\n")
    new_lines = lines[:start] + block + lines[end:]
    new_text = "".join(new_lines)
    write_atomic(output, new_text)
    return 0


def main():
    if len(sys.argv) < 2:
        print("usage: plan-check.py <validate|hash|template|categories|set-progress|replace-section> ...", file=sys.stderr)
        return 2
    command = sys.argv[1]
    args = sys.argv[2:]
    if command == "validate":
        return command_validate(args)
    if command == "hash":
        return command_hash(args)
    if command == "template":
        return command_template(args)
    if command == "categories":
        return command_categories(args)
    if command == "set-progress":
        return command_set_progress(args)
    if command == "replace-section":
        return command_replace_section(args)
    print(f"unknown command: {command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
