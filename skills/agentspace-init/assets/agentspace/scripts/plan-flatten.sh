#!/usr/bin/env bash
# Migrate workspace plan packages to the permanent flat layout plan/NNNN-slug/
# and plan/index.md with Parent topology. Locked plan.md files are never modified.
# Idempotent; --dry-run previews without writing.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

DRY=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  "") ;;
  *) as_die "Usage: plan-flatten.sh [--dry-run]" ;;
esac

as_lock
python3 - "$AS_ROOT" "$DRY" <<'PY'
import hashlib
import json
import os
import posixpath
from pathlib import Path
import re
import shutil
import sys

sys.dont_write_bytecode = True
as_root = Path(sys.argv[1])
dry = sys.argv[2] == "1"
sys.path.insert(0, str(as_root / "scripts"))
import plan_index


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def norm_link_in_pkg(pkg_dir, target):
    if not target or target.startswith(("http://", "https://", "mailto:", "#", "/", "plan:")):
        return target
    p = target
    if os.path.exists(os.path.normpath(os.path.join(pkg_dir, p))):
        return target
    while p.startswith("../"):
        p2 = p[3:]
        cand = os.path.normpath(os.path.join(pkg_dir, p2))
        if os.path.exists(cand):
            return p2
        p = p2
    return target


def fix_md_links(text, file_dir):
    def repl(m):
        pre, tgt, post = m.group(1), m.group(2), m.group(3)
        anchor = ""
        if "#" in tgt:
            tgt, anchor = tgt.split("#", 1)
            anchor = "#" + anchor
        fixed = norm_link_in_pkg(file_dir, tgt)
        return pre + fixed + anchor + post
    return re.sub(r"(\]\()([^)\s]+)((?:\s+\"[^\"]*\")?\))", repl, text)


pre_hashes = {}
for sub in ("todo", "done", ""):
    base = as_root / "plan" / sub if sub else as_root / "plan"
    if not base.is_dir():
        continue
    for d in sorted(base.iterdir()):
        if d.is_dir() and re.match(r"^\d{4,}-", d.name) and (d / "plan.md").is_file():
            pid = d.name.split("-")[0]
            pre_hashes[pid] = sha256(d / "plan.md")

moved = 0
changed_files = set()

if dry:
    for sub in ("todo", "done"):
        b = as_root / "plan" / sub
        if b.is_dir():
            moved += sum(1 for d in b.iterdir() if d.is_dir() and re.match(r"^\d{4,}-", d.name))
    _, rows, _ = plan_index.read_index(as_root) if (as_root / "plan" / "index.md").is_file() else ([], {}, [])
    print(f"relocated {moved} plan package(s) would be moved to plan/ (dry-run)")
    print("nothing")
    raise SystemExit(0)

for sub in ("todo", "done"):
    b = as_root / "plan" / sub
    if not b.is_dir():
        continue
    for d in sorted(list(b.iterdir())):
        if d.is_dir() and re.match(r"^\d{4,}-", d.name):
            dst = as_root / "plan" / d.name
            if dst.exists():
                raise SystemExit(f"error: flatten destination already exists: {dst} — refusing to overwrite")
            os.rename(str(d), str(dst))
            moved += 1
    for junk in (".gitkeep", ".DS_Store"):
        jf = b / junk
        if jf.is_file():
            jf.unlink()
    try:
        b.rmdir()
    except OSError:
        pass

try:
    _, rows, order = plan_index.read_index(as_root)
except Exception:
    rows, order = {}, []

today = __import__("datetime").date.today().isoformat()
for d in plan_index.iter_pkg_dirs(as_root):
    pid = d.name.split("-")[0]
    if pid in rows:
        r = rows[pid]
        if not (r.get("Parent") or ""):
            r["Parent"] = "-"
        r["Link"] = f"[{d.name}/plan.md]({d.name}/plan.md)"
        if not (r.get("Plan") or "").strip() or r.get("Plan") == "-":
            r["Plan"] = d.name
        continue
    st = plan_index.progress_status(d) or "todo"
    kind = plan_index.plan_kind(d) or "dev-plan"
    cdate = plan_index.frontmatter_value(d / "plan.md", "created") or today
    contract = sha256(d / "plan.md") if st != "todo" else "-"
    result = st if st != "todo" else "-"
    rows[pid] = {
        "ID": pid, "Kind": kind, "Parent": "-", "Plan": d.name, "Status": st,
        "Created": cdate, "Completed": today if st in plan_index.TERMINAL else "-",
        "Result": result, "Contract": contract, "Link": f"[{d.name}/plan.md]({d.name}/plan.md)",
    }
    order.append(pid)

plan_index.write_index(as_root, rows, order)
changed_files.add("plan/index.md")

old_rows_snapshot = {pid: dict(r) for pid, r in rows.items()}
text_files = []
for p in sorted(as_root.rglob("*")):
    if not p.is_file() or p.is_symlink():
        continue
    rel = p.relative_to(as_root).as_posix()
    if rel.startswith((".git/", "scripts/", "templates/", "rule/")):
        continue
    if rel == "plan.md" or rel == "plan/index.md" or rel.endswith("envelope.json"):
        continue
    if rel.startswith("plan/") and rel.endswith("/plan.md"):
        # pinned plan contract — never touch
        continue
    if not (rel.endswith(".md") or rel.endswith(".jsonl") or rel == ".gitignore"):
        continue
    if ".scripts-tmp." in rel:
        continue
    text_files.append(p)

rewritten = 0
for p in text_files:
    rel = p.relative_to(as_root).as_posix()
    raw = p.read_text(encoding="utf-8", errors="strict")
    new = raw.replace("plan/todo", "plan").replace("plan/done", "plan")
    if rel.endswith(".md") and rel.startswith("plan/"):
        new = fix_md_links(new, p.parent)
    if new != raw:
        plan_index.atomic_write_text(p, new)
        changed_files.add(rel)
        rewritten += 1

for pid, r in list(rows.items()):
    pkg = plan_index.find_pkg(as_root, pid)
    if pkg is None:
        continue
    want_link = f"{pkg.name}/plan.md"
    if rows[pid].get("Link") != want_link:
        rows[pid]["Link"] = want_link
plan_index.write_index(as_root, rows, sorted(rows.keys(), key=lambda x: int(x)))
for pid, r in rows.items():
    if r.get("Kind") == "research-plan":
        if plan_index.render_child_plans(as_root, pid):
            ppkg = plan_index.find_pkg(as_root, pid)
            if ppkg is not None:
                changed_files.add((ppkg / "progress.md").relative_to(as_root).as_posix())
if plan_index.rebuild_plan_view(as_root):
    changed_files.add("plan.md")

for pid, old_sha in pre_hashes.items():
    pkg = plan_index.find_pkg(as_root, pid)
    if pkg is None or sha256(pkg / "plan.md") != old_sha:
        raise SystemExit(f"error: locked plan.md hash changed during migration for plan:{pid}")

summary_parts = []
if moved or rewritten or changed_files - {"plan/index.md"}:
    if moved:
        summary_parts.append(f"relocated {moved} plan package(s) to plan/NNNN-slug/")
    if rewritten:
        summary_parts.append(f"rewritten {rewritten} file(s) with updated plan paths/links")
if not summary_parts:
    print("nothing")
else:
    for line in summary_parts:
        print(line)
PY
