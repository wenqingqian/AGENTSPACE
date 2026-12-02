#!/usr/bin/env bash
# t56: skill taxonomy and description budgets — every AGENTSPACE skill is
# classified active (explicit-only, routing label) or passive (auto-triggered
# from the description) in skills/SKILL-TAXONOMY.md; active descriptions start
# with the explicit-only prefix and fit 256 chars; passive descriptions carry
# the auto-trigger context and fit 1024; command wrappers stay thin; the
# deprecated parallel description carries no generic trigger; the listings fit
# the total budgets.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$REPO" <<'PY'
import glob
import os
import re
import sys

root = sys.argv[1]
tax_path = os.path.join(root, "skills", "SKILL-TAXONOMY.md")
if not os.path.isfile(tax_path):
    raise SystemExit("FAIL: skills/SKILL-TAXONOMY.md missing")
tax = open(tax_path, encoding="utf-8").read()
classes = {}
for match in re.finditer(r"^\| `([a-z0-9-]+)` \| `(active|passive)` \|", tax, re.M):
    classes[match.group(1)] = match.group(2)
if not classes:
    raise SystemExit("FAIL: no class rows in skills/SKILL-TAXONOMY.md")

PREFIX = {".md": "Explicit-only:", ".zh-CN.md": "仅显式:"}
# The xskills active template: fixed opening + one identity line. The
# deprecated parallel skill is the deliberate exception (minimal label).
OPENING = {
    ".md": "Explicit-only: invoked ONLY when the user explicitly requests this skill by name or its keywords",
    ".zh-CN.md": "仅显式: 仅在用户显式指名该 skill 或其关键词",
}
PARALLEL_BANNED = ("work on two plans", "parallel development", "parallel plans",
                   "并行启动", "同时做第二个", "set up a parallel workspace")


def description(path):
    text = open(path, encoding="utf-8").read()
    match = re.search(r"^description:[ \t]*(.*)$", text, re.M)
    if not match:
        raise SystemExit("FAIL: missing description in " + path)
    return match.group(1).strip().strip('"')


errors = []
for suffix in (".md", ".zh-CN.md"):
    total = 0
    for directory in sorted(glob.glob(os.path.join(root, "skills", "*"))):
        name = os.path.basename(directory)
        if not os.path.isdir(directory):
            continue
        path = os.path.join(directory, "SKILL" + suffix)
        if not os.path.isfile(path):
            continue
        if name not in classes:
            errors.append(f"{name} is not classified in skills/SKILL-TAXONOMY.md")
            continue
        text = description(path)
        total += len(text)
        cls = classes[name]
        limit = 256 if cls == "active" else 1024
        if len(text) > limit:
            errors.append(f"{name}{suffix} description {len(text)} > {limit} ({cls})")
        if cls == "active" and not text.startswith(PREFIX[suffix]):
            errors.append(f"{name}{suffix} active description must start with {PREFIX[suffix]!r}")
        if cls == "active" and name != "agentspace-parallel" and not text.startswith(OPENING[suffix]):
            errors.append(f"{name}{suffix} active description must use the fixed opening {OPENING[suffix]!r}")
        if cls == "passive" and text.startswith(PREFIX[suffix]):
            errors.append(f"{name}{suffix} passive description must be auto-trigger text, not an explicit-only label")
        if name == "agentspace-parallel":
            low = text.lower()
            if "deprecated" not in low and "已弃用" not in low:
                errors.append(f"{name}{suffix} description does not say deprecated")
            if "forbidden" not in low and "禁止" not in low:
                errors.append(f"{name}{suffix} description does not say it is forbidden to use")
            for phrase in PARALLEL_BANNED:
                if phrase in low:
                    errors.append(f"{name}{suffix} description carries generic trigger '{phrase}'")
    if total > 6000:
        errors.append(f"skill descriptions{suffix} total {total} > 6000")

cmd_total = 0
for path in sorted(glob.glob(os.path.join(root, "commands", "*.md"))):
    n = len(description(path))
    cmd_total += n
    if n > 256:
        errors.append(f"{os.path.basename(path)} description {n} > 256")
if cmd_total > 1800:
    errors.append(f"command descriptions total {cmd_total} > 1800")

if errors:
    for error in errors:
        print("FAIL:", error)
    raise SystemExit(1)
print("PASS t56")
PY
