#!/usr/bin/env python3
"""Report-only content checks used by doctor.sh.

Usage: doctor-content.py <workspace-root> links|data

links: every tracked Markdown document except the script-managed table files,
       plan/base/ (immutable) and handoff/ (disposable) — a relative link that
       does not resolve from the document's own directory is reported.
data:  iteration readmes' Data artifacts section and notes' Data: lines — a
       referenced artifact that exists neither in the iteration/note directory
       nor at the workspace root is reported.

Output is one message per line; the caller prefixes [hint]. No file is written
and the exit code is 0 for findings (the caller owns presentation).
"""
import glob
import os
import re
import subprocess
import sys

TABLE_FILES = {
    "plan.md", "plan/index.md", "iterations.md", "iterations/index.md",
    "exp.md", "exp/index.md", "register.md",
}
SKIP_PREFIXES = ("plan/base/", "handoff/", "scripts/", "templates/")
LINK_RE = re.compile(r"\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
BACKTICK_RE = re.compile(r"`([^`]+)`")
DATA_LINE_RE = re.compile(r"^>\s*(?:Data|数据)\s*[:：]\s*(.+)$")


def tracked_files(root, glob):
    try:
        proc = subprocess.run(
            ["git", "-C", root, "ls-files", glob],
            capture_output=True, text=True, check=False,
        )
    except OSError:
        return []
    return [line for line in proc.stdout.splitlines() if line]


def visible_lines(text):
    """Yield (lineno, line) outside fenced blocks and HTML comments."""
    in_fence = False
    in_comment = False
    for lineno, line in enumerate(text.splitlines(), 1):
        if in_comment:
            if "-->" in line:
                line = line.split("-->", 1)[1]
                in_comment = False
            else:
                continue
        while "<!--" in line:
            before, rest = line.split("<!--", 1)
            if "-->" in rest:
                line = before + rest.split("-->", 1)[1]
            else:
                line = before
                in_comment = True
                break
        if re.match(r"^\s*(```|~~~)", line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        line = re.sub(r"`[^`]*`", "", line)
        yield lineno, line


def check_links(root):
    for rel in tracked_files(root, "*.md"):
        if rel in TABLE_FILES or rel.startswith(SKIP_PREFIXES):
            continue
        path = os.path.join(root, rel)
        try:
            text = open(path, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        base = os.path.dirname(rel)
        for lineno, line in visible_lines(text):
            for match in LINK_RE.finditer(line):
                target = match.group(1)
                if target.startswith(("http://", "https://", "mailto:", "tel:", "#", "/")):
                    continue
                target_path = target.split("#", 1)[0]
                if not target_path:
                    continue
                resolved = os.path.normpath(os.path.join(base, target_path))
                if not os.path.exists(os.path.join(root, resolved)):
                    print(f"{rel}:{lineno}: broken content link -> {target}")


def artifact_targets(text):
    for line in text.splitlines():
        for match in LINK_RE.finditer(line):
            target = match.group(1)
            if target.startswith(("http://", "https://", "mailto:", "tel:", "#", "/")):
                continue
            yield target.split("#", 1)[0]
        for match in BACKTICK_RE.finditer(line):
            token = match.group(1).strip()
            if "/" in token and not token.startswith(("http://", "https://")):
                yield token


def check_data(root):
    seen = set()
    for rel in tracked_files(root, "iterations/iteration_*/readme.md"):
        path = os.path.join(root, rel)
        try:
            text = open(path, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        lines = text.splitlines()
        in_section = False
        target_lines = []
        for line in lines:
            if re.match(r"^## Data artifacts\s*$", line):
                in_section = True
                continue
            if in_section and re.match(r"^## ", line):
                break
            if in_section:
                target_lines.append(line)
        base = os.path.dirname(rel)
        for line in target_lines:
            for target in artifact_targets(line):
                if target in seen:
                    continue
                seen.add(target)
                if os.path.exists(os.path.join(root, base, target)) or os.path.exists(os.path.join(root, target)):
                    continue
                print(f"{rel}: data artifact missing -> {target}")
    for rel in tracked_files(root, "notes/*.md"):
        path = os.path.join(root, rel)
        try:
            text = open(path, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        base = os.path.dirname(rel)
        for line in text.splitlines():
            match = DATA_LINE_RE.match(line)
            if not match:
                continue
            for target in artifact_targets(match.group(1)):
                if target in seen:
                    continue
                seen.add(target)
                if os.path.exists(os.path.join(root, base, target)) or os.path.exists(os.path.join(root, target)):
                    continue
                print(f"{rel}: data artifact missing -> {target}")


def strip_comments(value):
    return re.sub(r"<!--.*?-->", "", value, flags=re.S).strip()


def note_fields(text):
    fields = {}
    for line in text.splitlines():
        if line.startswith("## "):
            break
        match = re.match(r"^>\s*(Created|Tags|Source|Status|Supersedes|Current)\s*:\s*(.*)$", line)
        if match:
            fields[match.group(1).lower()] = strip_comments(match.group(2))
    return fields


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


def split_row(line):
    return re.split(r"(?<!\\)\|", line.rstrip("\n"))


def check_notes(root):
    notes_path = os.path.join(root, "notes.md")
    rows = {}
    if os.path.isfile(notes_path):
        try:
            lines = open(notes_path, "r", encoding="utf-8", errors="replace").read().splitlines()
        except OSError:
            lines = []
        for line in lines:
            if not line.startswith("| ") or line.startswith("| ---"):
                continue
            parts = split_row(line)
            if len(parts) < 7:
                continue
            link = parts[6]
            match = re.search(r"notes/([^)\]\s]+?\.md)", link)
            if match:
                rows[match.group(1)] = parts[3].strip().replace("\\|", "|")
    for path in sorted(glob.glob(os.path.join(root, "notes", "*.md"))):
        base = os.path.basename(path)
        try:
            text = open(path, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        fields = note_fields(text)
        current = fields.get("current", "") or conclusion_line(text)
        if not fields.get("status"):
            print(f"notes/{base}: missing > Status: — run notes-migrate.sh")
        if not fields.get("current"):
            print(f"notes/{base}: missing > Current: — run notes-migrate.sh")
        if fields.get("status") == "superseded" and not fields.get("supersedes"):
            print(f"notes/{base}: Status superseded without > Supersedes: — name the replaced note")
        tags = fields.get("tags", "")
        if tags and not re.fullmatch(r"[a-z0-9-]+(/[a-z0-9-]+)*", tags):
            print(f"notes/{base}: Tags should be lowercase ASCII slash-separated, one concept per tag")
        if base not in rows:
            print(f"notes/{base}: no row in notes.md")
        elif current and rows[base] != current:
            print(f"notes.md: Takeaway for {base} differs from Current — run refresh-note-index.sh")


def main(argv):
    if len(argv) != 3 or argv[2] not in ("links", "data", "notes"):
        print("usage: doctor-content.py <workspace-root> links|data|notes", file=sys.stderr)
        return 2
    root, mode = argv[1], argv[2]
    if mode == "links":
        check_links(root)
    elif mode == "data":
        check_data(root)
    else:
        check_notes(root)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
