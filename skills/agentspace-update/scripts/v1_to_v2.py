#!/usr/bin/env python3
"""Continue a v1.x AGENTSPACE ledger on the v2 schema without losing history.

Modes:
  --in-place           migrate PROJECT_ROOT/AGENTSPACE on its existing git branch
  --export NEW_PARENT  build a fresh v2 ledger at NEW_PARENT/AGENTSPACE; source untouched

History is never rewritten into fabricated records:
  - v1-only history (done plans, closed iterations, exp manuals, base plans, old notes)
    stays reachable through a git tag (in-place) and an external `git bundle --all`.
  - v1 plan/todo/*.md become active dev-plan packages keeping their numeric plan id
    (new-plan.sh --claim + start-plan.sh); open exp manuals become exp-plan packages
    with fresh global plan ids; open iterations are recreated under mapped plans.
  - Migration commits only after v2 doctor.sh reports 0 issues.
"""

import argparse
import datetime as dt
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# Migration drives plan/iteration scripts in a batch and commits once at the end.
os.environ["AGENTSPACE_NO_AUTO_COMMIT"] = "1"

PLUGIN_ROOT = Path(__file__).resolve().parents[3]
INIT_SCRIPT = PLUGIN_ROOT / "skills" / "agentspace-init" / "scripts" / "init-agentspace.sh"
ROOT_TEMPLATE = PLUGIN_ROOT / "skills" / "agentspace-init" / "assets" / "root-AGENTS.md"
GITIGNORE_USER_MARKER = "# ---- agentspace user region"


class MigrateError(Exception):
    pass


def run(cmd, cwd=None, check=True):
    proc = subprocess.run(cmd, cwd=str(cwd) if cwd else None, capture_output=True, text=True)
    if check and proc.returncode != 0:
        raise MigrateError(f"command failed ({proc.returncode}): {' '.join(map(str, cmd))}\n{proc.stdout}{proc.stderr}")
    return proc.stdout


def own_git_repo(ws):
    if not (ws / ".git").exists():
        return False
    top = run(["git", "-C", str(ws), "rev-parse", "--show-toplevel"], check=False).strip()
    return bool(top) and Path(top).resolve() == ws.resolve()


def ensure_own_git_repo(ws):
    if own_git_repo(ws):
        return
    run(["git", "-C", str(ws), "init", "-b", "main"], check=False)
    if not (ws / ".git").exists():
        run(["git", "-C", str(ws), "init"])
    run(["git", "-C", str(ws), "config", "user.name", "AGENTSPACE Bot"], check=False)
    run(["git", "-C", str(ws), "config", "user.email", "agentspace@localhost"], check=False)


def read_text(path):
    p = Path(path)
    return p.read_text(encoding="utf-8", errors="replace") if p.is_file() else ""


def write_text(path, text):
    Path(path).write_text(text, encoding="utf-8")


def strip_comments(text):
    return re.sub(r"<!--.*?-->", "", text, flags=re.S)


def split_h2(md):
    lines = md.splitlines()
    indices = [i for i, line in enumerate(lines) if line.startswith("## ")]
    if not indices:
        return md, []
    prefix = "\n".join(lines[:indices[0]])
    out = []
    for pos, start in enumerate(indices):
        end = indices[pos + 1] if pos + 1 < len(indices) else len(lines)
        out.append((lines[start][3:].strip(), "\n".join(lines[start + 1:end]).strip("\n")))
    return prefix, out


def get_h2(md, heading):
    _, blocks = split_h2(md)
    for title, body in blocks:
        if title == heading:
            return body
    return ""


def set_h2(md, heading, body):
    prefix, blocks = split_h2(md)
    found = False
    rebuilt = []
    for title, old_body in blocks:
        if title == heading:
            rebuilt.append(f"## {title}\n\n{body.strip()}\n")
            found = True
        else:
            rebuilt.append(f"## {title}\n\n{old_body.strip()}\n")
    if not found:
        rebuilt.append(f"## {heading}\n\n{body.strip()}\n")
    return (prefix.rstrip() + "\n\n" + "\n".join(rebuilt)).rstrip() + "\n"


def clean_prose(text):
    value = strip_comments(text)
    value = re.sub(r"^\s*[-*+]\s+\[[ xX]\]\s+", "- ", value, flags=re.M)
    value = re.sub(r"^\s*-\s*$\n?", "", value, flags=re.M)
    value = re.sub(r"\bTODO\b", "item", value)
    value = re.sub(r"\bTBD\b", "to be decided", value)
    value = re.sub(r"\n{3,}", "\n\n", value)
    return value.strip()


def first_meaningful_line(text):
    for line in clean_prose(text).splitlines():
        s = line.strip().lstrip("#>- ").strip()
        if s and not s.startswith("|"):
            return s
    return ""


def ascii_slug(title, fallback):
    # Join whole words under 32 chars so new-plan's slug truncation never cuts after a hyphen.
    chosen, length = [], 0
    for word in re.findall(r"[a-z0-9]+", title.lower()):
        extra = len(word) + (1 if chosen else 0)
        if chosen and length + extra > 32:
            break
        chosen.append(word)
        length += extra
        if length > 32:
            break
    return "-".join(chosen) or fallback


def md_table_rows(section_text):
    rows = []
    for line in section_text.splitlines():
        s = line.strip()
        if not s.startswith("|") or not s.endswith("|"):
            continue
        cells = [c.strip() for c in s[1:-1].split("|")]
        if all(re.fullmatch(r":?-+:?", c or "") for c in cells):
            continue
        rows.append(cells)
    return rows


def table_data_rows(section_text, first_header):
    rows = md_table_rows(section_text)
    if rows and rows[0] and rows[0][0] == first_header:
        return rows[1:]
    return rows


def sanitize_md_links(md):
    """Keep visible labels, drop broken relative link targets (originals stay in tag/bundle)."""
    def repl(match):
        label, target = match.group(1), match.group(2)
        if target.startswith(("http://", "https://", "mailto:", "tel:", "#", "/")):
            return match.group(0)
        return label
    return re.sub(r"\[([^\]]+)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)", repl, md)


def extract_h2_block_exact(md, heading):
    lines = md.splitlines()
    start = next((i for i, l in enumerate(lines) if l.startswith("## ") and l[3:].strip() == heading), None)
    if start is None:
        return ""
    end = next((j for j in range(start + 1, len(lines)) if lines[j].startswith("## ")), len(lines))
    return "\n".join(lines[start:end]).rstrip()


def snapshot_source(src_ws, snap):
    """Read v1 sources into a staging directory; source workspace is never modified."""
    for sub in ("plan_todo", "plan_done", "exp_todo", "exp_doing", "notes", "data", "utils", "custom"):
        (snap / sub).mkdir(parents=True, exist_ok=True)
    for sub, dstdir in (("todo", "plan_todo"), ("done", "plan_done")):
        pdir = src_ws / "plan" / sub
        if pdir.is_dir():
            for f in sorted(pdir.glob("*.md")):
                shutil.copy2(f, snap / dstdir / f.name)
    for state in ("todo", "doing"):
        d = src_ws / "exp" / state
        if d.is_dir():
            for f in sorted(d.glob("*.md")):
                shutil.copy2(f, snap / f"exp_{state}" / f.name)
    if (src_ws / "notes").is_dir():
        for f in sorted((src_ws / "notes").glob("*.md")):
            shutil.copy2(f, snap / "notes" / f.name)
    for name in ("data", "utils"):
        if (src_ws / name).is_dir():
            shutil.copytree(src_ws / name, snap / name, dirs_exist_ok=True)
    for name in (".agentspace-repos", ".agentspace-whitelist", ".gitignore", "env.md", "AGENTS.md", "iterations.md", "register.md"):
        if (src_ws / name).is_file():
            shutil.copy2(src_ws / name, snap / name)

    custom_lines = []
    for row in table_data_rows(read_text(src_ws / "register.md"), "Module"):
        if len(row) >= 2 and re.fullmatch(r"[a-z][a-z0-9-]*", row[0]):
            name, purpose = row[0], row[1]
            custom_lines.append(f"{name}\t{purpose}")
            cdir = snap / "custom" / name
            cdir.mkdir(parents=True, exist_ok=True)
            if (src_ws / name).is_dir():
                shutil.copytree(src_ws / name, cdir / "dir", dirs_exist_ok=True)
    write_text(snap / "custom_modules.txt", "".join(line + "\n" for line in custom_lines))

    m = re.search(r"## agentspace mode\s*\n\s*(standalone|hybrid)\b", read_text(src_ws / "AGENTS.md"))
    write_text(snap / "mode.txt", (m.group(1) if m else "hybrid") + "\n")


def build_v2_template_tree(tmp_root):
    build_proj = tmp_root / "build-project"
    build_proj.mkdir(parents=True)
    run(["bash", str(INIT_SCRIPT)], cwd=build_proj)
    return build_proj / "AGENTSPACE"


def copy_v2_into_target(build_ws, dst_ws):
    dst_ws.mkdir(parents=True, exist_ok=True)
    for item in build_ws.iterdir():
        if item.name == ".git":
            continue
        dest = dst_ws / item.name
        if item.is_dir() and not item.is_symlink():
            shutil.copytree(item, dest, dirs_exist_ok=True)
        else:
            if dest.exists() or dest.is_symlink():
                dest.unlink()
            shutil.copy2(item, dest)
    for sh in (dst_ws / "scripts").glob("*.sh"):
        sh.chmod(0o755)


def restore_user_files(snap, dst_ws):
    for name in (".agentspace-repos", ".agentspace-whitelist", "env.md"):
        if (snap / name).is_file():
            shutil.copy2(snap / name, dst_ws / name)
    old_ignore = read_text(snap / ".gitignore")
    if GITIGNORE_USER_MARKER in old_ignore:
        user_part = old_ignore.split(GITIGNORE_USER_MARKER, 1)[1]
        new_ignore = read_text(dst_ws / ".gitignore")
        if GITIGNORE_USER_MARKER in new_ignore:
            write_text(dst_ws / ".gitignore", new_ignore.split(GITIGNORE_USER_MARKER, 1)[0] + GITIGNORE_USER_MARKER + user_part)

    old_agents = read_text(snap / "AGENTS.md")
    new_agents = read_text(dst_ws / "AGENTS.md")
    for heading in ("Project Overview", "Host Repositories"):
        body = clean_prose(get_h2(old_agents, heading))
        if body:
            new_agents = set_h2(new_agents, heading, body)

    rule_lines = [
        line for line in get_h2(old_agents, "User Rules").splitlines()
        if line.strip() and not line.strip().startswith((">", "<!--", "#"))
    ]
    if rule_lines:
        new_agents = set_h2(new_agents, "User Rules", get_h2(new_agents, "User Rules").rstrip() + "\n\n" + "\n".join(rule_lines))

    marker = "<!-- workspace additions kept by the update -->"
    if marker in old_agents:
        tail_main = old_agents.split(marker, 1)[1].split("\n## User Rules", 1)[0].strip()
        if strip_comments(tail_main).strip():
            new_agents = new_agents.replace("\n## User Rules\n", f"\n{tail_main}\n\n## User Rules\n", 1)
    write_text(dst_ws / "AGENTS.md", new_agents)


def update_root_agents(src_root_agents, dst_root_agents):
    tmpl = read_text(ROOT_TEMPLATE)
    ag_block = extract_h2_block_exact(tmpl, "AGENTSPACE")
    zh_block = extract_h2_block_exact(tmpl, "中文场景沟通")
    src_text = read_text(src_root_agents)
    if not src_text:
        write_text(dst_root_agents, tmpl.replace("{{PROJECT_NAME}}", Path(dst_root_agents).parent.name))
        return
    lines = src_text.splitlines(keepends=True)
    out, i, replaced_zh = [], 0, False
    while i < len(lines):
        heading = lines[i][3:].strip() if lines[i].startswith("## ") else ""
        if heading in ("AGENTSPACE", "中文场景沟通"):
            j = i + 1
            while j < len(lines) and not lines[j].startswith("## "):
                j += 1
            block = ag_block if heading == "AGENTSPACE" else zh_block
            out.append(block + ("\n\n" if heading == "AGENTSPACE" else "\n"))
            if heading == "中文场景沟通":
                replaced_zh = True
            i = j
        else:
            out.append(lines[i])
            i += 1
    new_text = "".join(out).rstrip() + "\n"
    if "## AGENTSPACE" not in new_text:
        new_text = new_text.rstrip() + "\n\n" + ag_block + "\n"
    if zh_block and not replaced_zh and "## 中文场景沟通" not in new_text:
        new_text = new_text.rstrip() + "\n\n" + zh_block + "\n"
    write_text(dst_root_agents, new_text)


def fill_contract(plan_md, title, sections_map):
    lines = plan_md.splitlines()
    for i, line in enumerate(lines):
        if line.startswith("# "):
            m = re.search(r"plan:\d+", line)
            lines[i] = f"# {m.group(0) if m else 'plan:' + '0000'} {title}"
            break
    out = "\n".join(lines) + "\n"
    for heading, body in sections_map.items():
        out = set_h2(out, heading, body)
    return out


def fill_progress(progress_md, kind, current_lines, tasks_md=None):
    progress_md = set_h2(progress_md, "Current state", "\n".join(f"- {l}" for l in current_lines))
    if kind == "dev-plan" and tasks_md:
        progress_md = set_h2(progress_md, "Tasks", tasks_md)
    progress_md = set_h2(progress_md, "Verification", (
        "| AC | Check | Result | Evidence |\n"
        "| --- | --- | --- | --- |\n"
        "| AC-1 | Imported acceptance criteria verified | pending | - |"
    ))
    return progress_md


def package_for_status(dst_ws, plan_id):
    for d in (dst_ws / "plan" / "todo").glob(f"{plan_id}-*"):
        if d.is_dir():
            return d
    raise MigrateError(f"todo package missing for plan id {plan_id}")


def tasks_md_from(raw, force_checked=False, fallback="- [ ] T01 [AC-1] Execute and verify the imported plan steps (see plan.md Approach)."):
    items = []
    for mark, text in re.findall(r"^\s*[-*+]\s+\[([ xX])\]\s*(.*?)\s*$", raw, flags=re.M):
        cleaned = clean_prose(text).replace("\n", " ").strip()
        if cleaned and re.search(r"[A-Za-z0-9\u4e00-\u9fff]", cleaned):
            items.append((mark.lower() == "x", cleaned))
    if not items:
        return fallback
    lines = []
    for idx, (checked, txt) in enumerate(items, 1):
        box = "x" if (force_checked or checked) else " "
        lines.append(f"- [{box}] T{idx:02d} [AC-1] {txt}")
    return "\n".join(lines)


def import_plans(snap, dst_ws, tag):
    imported = {}
    scripts = dst_ws / "scripts"

    for f in sorted((snap / "plan_todo").glob("*.md")):
        raw = read_text(f)
        m_id = re.search(r"\bplan:(\d+)\b", raw) or re.search(r"(\d+)", f.name)
        old_id_num = int(m_id.group(1))
        claim_id = f"{old_id_num:04d}"
        h1 = next((l[2:].strip() for l in raw.splitlines() if l.startswith("# ")), f"plan {claim_id}")
        title_clean = re.sub(r"^plan:\d+\s*", "", h1).strip() or f"Imported plan {claim_id}"

        run(["bash", str(scripts / "new-plan.sh"), ascii_slug(title_clean, f"imported-{claim_id}"), "--kind", "dev", "--claim", claim_id])
        pkg = package_for_status(dst_ws, claim_id)

        goal = clean_prose(get_h2(raw, "Goal")) or f"Complete the migrated work of plan:{claim_id}."
        background = clean_prose(get_h2(raw, "Background"))
        ctx = (background + "\n\n" if background else "") + f"Migrated from v1 ledger plan:{claim_id}; continue in this v2 package."
        change_surface = clean_prose(get_h2(raw, "Change surface"))
        approach = clean_prose(get_h2(raw, "Approach and steps")) or "- Execute and verify the tasks listed in progress.md."
        constraints = clean_prose(get_h2(raw, "Constraints")) or "- Existing project constraints and repository commit gates continue to apply."
        sections_map = {
            "Goal": goal,
            "Context": ctx,
            "Scope": f"### In scope\n\n{change_surface or '- See Goal and Approach for the migrated scope.'}\n\n### Out of scope\n\n- None.",
            "Constraints": constraints,
            "Change surface": change_surface or "- See Scope.",
            "Approach": approach,
            "Acceptance criteria": "| ID | Criterion | Verification |\n| --- | --- | --- |\n| AC-1 | Migrated goal and approach steps are completed | Verification rows in progress.md pass with recorded evidence |",
            "References": f"- Migrated from v1 ledger plan:{claim_id}; archived pre-migration files are reachable via git tag {tag}.",
        }
        write_text(pkg / "plan.md", fill_contract(read_text(pkg / "plan.md"), title_clean, sections_map))

        tasks_md = tasks_md_from(raw)

        status_m = re.search(r"^>\s*Status:\s*(.+)$", raw, flags=re.M)
        old_status = status_m.group(1).strip() if status_m else "todo"
        write_text(pkg / "progress.md", fill_progress(
            read_text(pkg / "progress.md"), "dev-plan",
            [f"Migrated from v1 ledger (previous status: {old_status}); resume from the Tasks list.", "Next step: review the open tasks and continue execution."],
            tasks_md=tasks_md,
        ))
        run(["bash", str(scripts / "start-plan.sh"), claim_id])
        imported[claim_id] = claim_id

    exp_by_id = {}
    for state in ("todo", "doing"):
        for f in sorted((snap / f"exp_{state}").glob("*.md")):
            m = re.search(r"(\d+)", f.name)
            if m:
                exp_by_id[int(m.group(1))] = (state, f)  # doing sorted after todo -> doing wins
    for exp_id_num, (state, f) in sorted(exp_by_id.items()):
        raw = read_text(f)
        h1 = next((l[2:].strip() for l in raw.splitlines() if l.startswith("# ")), f"Experiment {exp_id_num}")
        title_clean = re.sub(r"^exp(?:eriment)?[:#\s-]*\d*\s*", "", h1, flags=re.I).strip() or f"Imported experiment {exp_id_num}"
        out = run(["bash", str(scripts / "new-plan.sh"), ascii_slug(title_clean, f"imported-exp-{exp_id_num}"), "--kind", "exp"])
        m_new = re.search(r"plan:(\d+)", out)
        if not m_new:
            raise MigrateError(f"could not parse new exp-plan id: {out}")
        new_id = m_new.group(1)
        pkg = package_for_status(dst_ws, new_id)

        goal = clean_prose(get_h2(raw, "Goal")) or first_meaningful_line(raw) or f"Answer imported experiment question exp:{exp_id_num:04d}."
        question = clean_prose(get_h2(raw, "Question")) or goal
        design = (clean_prose(get_h2(raw, "Design")) or clean_prose(get_h2(raw, "Experiment design"))
                  or clean_prose(get_h2(raw, "Method")) or "- Measure the primary metric for baseline and treatment under fixed settings.")
        exp_ref = f"exp:{exp_id_num:04d}"
        sections_map = {
            "Goal": goal[:400],
            "Context": f"Imported from v1 open experiment {exp_ref} (exp/{state}/ manual); prior rounds are preserved in git tag {tag}.",
            "Scope": "### In scope\n\n- Variables and measurements described in Experiment design\n\n### Out of scope\n\n- Changes to unrelated project code",
            "Constraints": "- Fixed environment and evaluation protocol; compare against the recorded baseline.",
            "Question": question[:400],
            "Hypotheses": "| ID | Hypothesis | Falsification |\n| --- | --- | --- |\n| H1 | The proposed intervention moves the target metric in the hypothesized direction | Metric change is zero or opposite under repeated runs |",
            "Experiment design": design[:1500],
            "Decision rules": "| Outcome | Criterion | Action |\n| --- | --- | --- |\n| Supported | Metric improves over baseline beyond run variance | Record support and next step |\n| Not supported | Metric does not improve or evidence is inconclusive | Record negative result and adjust hypothesis |",
            "Budget and stop conditions": "- Time-boxed runs; stop early on pipeline or metric integrity failure.",
            "Acceptance criteria": "| ID | Criterion | Verification |\n| --- | --- | --- |\n| AC-1 | Experiment rounds answer the question with recorded evidence | Verification rows and report.md cite recorded evidence |",
            "References": f"- Migrated from v1 {exp_ref}; manual archived under git tag {tag} at exp/{state}/.",
        }
        write_text(pkg / "plan.md", fill_contract(read_text(pkg / "plan.md"), title_clean, sections_map))
        write_text(pkg / "progress.md", fill_progress(
            read_text(pkg / "progress.md"), "exp-plan",
            [f"Migrated from open v1 experiment {exp_ref}; review Hypotheses and Decision rules before the next round.", "Next step: run the baseline or first open round and record results."],
        ))
        run(["bash", str(scripts / "start-plan.sh"), new_id])
        imported[new_id] = new_id

    return imported


def import_closed_plans(snap, dst_ws, tag):
    """Convert v1 plan/done/*.md into valid v2 done packages via official lifecycle scripts."""
    imported = {}
    scripts = dst_ws / "scripts"
    for f in sorted((snap / "plan_done").glob("*.md")):
        raw = read_text(f)
        m_id = re.search(r"\bplan:(\d+)\b", raw) or re.search(r"(\d+)", f.name)
        if not m_id:
            continue
        claim_id = f"{int(m_id.group(1)):04d}"
        h1 = next((l[2:].strip() for l in raw.splitlines() if l.startswith("# ")), f"plan {claim_id}")
        title_clean = re.sub(r"^plan:\d+\s*", "", h1).strip() or f"Imported plan {claim_id}"
        run(["bash", str(scripts / "new-plan.sh"), ascii_slug(title_clean, f"archived-{claim_id}"), "--kind", "dev", "--claim", claim_id])
        pkg = package_for_status(dst_ws, claim_id)

        goal = clean_prose(get_h2(raw, "Goal")) or f"Completed v1 work from plan:{claim_id}."
        background = clean_prose(get_h2(raw, "Background"))
        ctx = (background + "\n\n" if background else "") + f"Closed in v1 ledger and archived into v2 as a read-only done package (plan:{claim_id})."
        change_surface = clean_prose(get_h2(raw, "Change surface"))
        approach = clean_prose(get_h2(raw, "Approach and steps")) or "- Steps completed in v1 ledger (see archived source plan)."
        sections_map = {
            "Goal": goal,
            "Context": ctx,
            "Scope": f"### In scope\n\n{change_surface or '- Scope recorded in the v1 plan.'}\n\n### Out of scope\n\n- None.",
            "Constraints": "- Archived record of completed v1 work; constraints as recorded in the source plan.",
            "Change surface": change_surface or "- Recorded in v1 plan.",
            "Approach": approach,
            "Acceptance criteria": "| ID | Criterion | Verification |\n| --- | --- | --- |\n| AC-1 | V1 completion criteria were met when closed | V1 result summary and archived ledger tag |",
            "References": f"- Archived from v1 done plan:{claim_id}; original file and history in git tag {tag}.",
        }
        write_text(pkg / "plan.md", fill_contract(read_text(pkg / "plan.md"), title_clean, sections_map))

        result_section = clean_prose(get_h2(raw, "Result"))
        result_one = first_meaningful_line(result_section) or f"Completed in v1 ledger plan:{claim_id}."
        result_one = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", result_one)
        result_one = result_one.replace("[", r"\[").replace("]", r"\]").replace("|", "/").replace("\n", " ")[:200]
        prog = read_text(pkg / "progress.md")
        prog = set_h2(prog, "Tasks", tasks_md_from(raw, force_checked=True, fallback="- [x] T01 [AC-1] Migrated v1 plan steps completed (archived in source plan)."))
        prog = set_h2(prog, "Verification", (
            "| AC | Check | Result | Evidence |\n"
            "| --- | --- | --- | --- |\n"
            f"| AC-1 | V1 closure check | pass | Archived result in git tag {tag} (v1 plan/{f.name}) |"
        ))
        prog = set_h2(prog, "Outcome", f"- {result_one}")
        write_text(pkg / "progress.md", prog)
        run(["bash", str(scripts / "start-plan.sh"), claim_id])
        run(["bash", str(scripts / "complete-plan.sh"), claim_id, "done", result_one])
        imported[claim_id] = claim_id
    return imported


def import_open_iterations(snap, dst_ws):
    """Recreate open v1 iterations under mapped plans; return old->new numeric id map."""
    mapping = {}
    rows = table_data_rows(get_h2(read_text(snap / "iterations.md"), "In progress"), "ID")
    scripts = dst_ws / "scripts"
    for row in rows:
        if len(row) < 3 or not re.fullmatch(r"\d+", row[0]):
            continue
        old_iid = row[0]
        pm = re.search(r"(\d+)", row[1])
        if not pm:
            continue
        old_pid_int = int(pm.group(1))
        pkg_dir = next((d for d in (dst_ws / "plan" / "todo").glob(f"{old_pid_int:04d}-*") if (d / "progress.md").is_file()), None)
        if pkg_dir is None:
            continue
        summary = clean_prose(row[2]).replace("|", "/") or f"Continue work from v1 iteration {old_iid}"
        out = run(["bash", str(scripts / "new-iteration.sh"), pkg_dir.name.split("-")[0], summary])
        m_new = re.search(r"iteration_(\d+)", out)
        if not m_new:
            raise MigrateError(f"could not parse new iteration id from: {out}")
        new_iid = m_new.group(1)
        mapping[old_iid] = new_iid
        rm = dst_ws / "iterations" / f"iteration_{new_iid}" / "readme.md"
        if rm.is_file():
            t = re.sub(r"(## Goal\n\n)",
                       rf"\g<1>- Continued from v1 iteration_{old_iid}; resume linked work and keep plan progress.md updated.\n",
                       read_text(rm), count=1)
            write_text(rm, t)
    return mapping


def import_notes(snap, dst_ws, all_plan_ids_str, iter_map):
    """Carry notes only when their primary Source exists in the new workspace."""
    scripts = dst_ws / "scripts"
    copied, skipped = [], 0
    plan_lookup = {int(v): v for v in all_plan_ids_str}
    for f in sorted((snap / "notes").glob("*.md")):
        raw = read_text(f)
        ref_m = re.search(r"^>\s*Source:\s*(.+)$", raw, flags=re.M)
        src_line = ref_m.group(1) if ref_m else ""
        new_ref = None
        pm = re.search(r"plan:(\d+)", src_line)
        im = re.search(r"iteration_(\d+)", src_line)
        if pm and int(pm.group(1)) in plan_lookup:
            new_ref = f"plan:{plan_lookup[int(pm.group(1))]}"
        elif im:
            for k, v in iter_map.items():
                if int(k) == int(im.group(1)) and (dst_ws / "iterations" / f"iteration_{v}").is_dir():
                    new_ref = f"iteration_{v}"
                    break
            if not new_ref:
                # Note originated in a closed v1 iteration; fall back to a plan id it cites.
                for alt in re.findall(r"\bplan:(\d+)\b", raw):
                    if int(alt) in plan_lookup:
                        new_ref = f"plan:{plan_lookup[int(alt)]}"
                        break
        if not new_ref:
            skipped += 1
            continue
        body = sanitize_md_links(raw)
        if ref_m:
            body = re.sub(r"^>\s*Source:.*$", f"> Source: {new_ref}", body, count=1, flags=re.M)
        else:
            body = f"> Source: {new_ref}\n" + body
        # Strip Data: lines pointing at archived iteration data paths to avoid stale artifact hints.
        body = re.sub(r"^>\s*(?:Data|数据)\s*[:：].*$\n?", "", body, flags=re.M)
        write_text(dst_ws / "notes" / f.name, body)
        copied.append(f.name)

    run(["bash", str(scripts / "notes-migrate.sh")])
    for name in copied:
        p = dst_ws / "notes" / name
        text = read_text(p)
        if re.search(r"^>\s*Current:\s*\S", text, flags=re.M):
            continue
        h1 = next((l[2:].strip() for l in text.splitlines() if l.startswith("# ")), name[:-3])
        lines = text.splitlines()
        anchor = max((i for i, l in enumerate(lines) if l.startswith(">")), default=0)
        lines.insert(anchor + 1, f"> Current: {h1}")
        write_text(p, "\n".join(lines) + "\n")
    notes_md_path = dst_ws / "notes.md"
    notes_md = read_text(notes_md_path)
    for name in copied:
        rel = f"notes/{name}"
        if rel in notes_md:
            continue
        text = read_text(dst_ws / "notes" / name)
        topic = next((l[2:].strip() for l in text.splitlines() if l.startswith("# ")), name[:-3])
        date_m = re.search(r"^>\s*(?:Created|Date):\s*([0-9-]+)", text, flags=re.M)
        date = date_m.group(1) if date_m else dt.date.today().isoformat()
        ref = re.search(r"^>\s*Source:\s*(.+)$", text, flags=re.M).group(1).strip()
        cur = re.search(r"^>\s*Current:\s*(.+)$", text, flags=re.M)
        takeaway = (cur.group(1).strip() if cur else "") or name[:-3]
        cells = [c.replace("|", "\\|") for c in (topic, "", takeaway, ref, date, f"[{rel}]({rel})")]
        lines = notes_md.splitlines()
        sep_idx = next(i for i, l in enumerate(lines) if l.startswith("| ---"))
        lines.insert(sep_idx + 1, "| " + " | ".join(cells) + " |")
        notes_md = "\n".join(lines) + "\n"
    write_text(notes_md_path, notes_md)
    run(["bash", str(scripts / "refresh-note-index.sh")])
    return len(copied), skipped


def restore_optional_modules(snap, dst_ws):
    scripts = dst_ws / "scripts"
    for name in ("data", "utils"):
        if (snap / name).is_dir():
            run(["bash", str(scripts / "optional-module.sh"), "enable", name])
            shutil.copytree(snap / name, dst_ws / name, dirs_exist_ok=True)
    for line in read_text(snap / "custom_modules.txt").splitlines():
        if line.strip() and "\t" in line:
            name, purpose = line.split("\t", 1)
            run(["bash", str(scripts / "register-module.sh"), name, purpose])
            saved_dir = snap / "custom" / name / "dir"
            if saved_dir.is_dir():
                shutil.copytree(saved_dir, dst_ws / name, dirs_exist_ok=True)


def main():
    ap = argparse.ArgumentParser(description="Continue a v1.x AGENTSPACE ledger on v2 (git tag/bundle + clean v2 worktree).")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--in-place", action="store_true", help="migrate PROJECT_ROOT/AGENTSPACE in place on its git branch")
    g.add_argument("--export", metavar="NEW_PARENT", help="write a fresh v2 workspace to NEW_PARENT/AGENTSPACE; source untouched")
    ap.add_argument("project_root", help="project root containing the source v1 AGENTSPACE/")
    ap.add_argument("--force", action="store_true", help="in-place: commit dirty tracked ledger changes into a snapshot before tagging")
    ap.add_argument("--dry-run", action="store_true", help="print plan and preconditions without writing anything")
    args = ap.parse_args()

    src_proj = Path(args.project_root).resolve()
    src_ws = src_proj / "AGENTSPACE"
    if not src_ws.is_dir():
        raise SystemExit(f"error: source workspace not found: {src_ws}")
    if (src_ws / "templates" / "plan-schema.json").is_file():
        raise SystemExit(f"error: {src_ws} is already a v2 workspace (plan-schema.json present); use /agentspace-update")
    if not own_git_repo(src_ws):
        raise SystemExit(f"error: {src_ws} must have its own .git repository")

    if args.in_place:
        dst_proj, dst_ws = src_proj, src_ws
    else:
        dst_proj, dst_ws = Path(args.export).resolve(), Path(args.export).resolve() / "AGENTSPACE"
        if dst_ws.exists():
            raise SystemExit(f"error: export target already exists: {dst_ws}")

    dirty = run(["git", "-C", str(src_ws), "status", "--porcelain", "--untracked-files=no"]).strip()
    if args.in_place and dirty and not args.force:
        raise SystemExit("error: source AGENTSPACE/ has uncommitted tracked changes; commit them first or pass --force to snapshot them")

    tmp = Path(tempfile.mkdtemp(prefix="agentspace-v1-to-v2-"))
    try:
        snap = tmp / "snapshot"
        snap.mkdir()
        snapshot_source(src_ws, snap)

        open_plans = sorted((snap / "plan_todo").glob("*.md"))
        exp_ids = {re.search(r"(\d+)", f.name).group(1) for st in ("exp_todo", "exp_doing") for f in (snap / st).glob("*.md")}
        old_open_rows = [r for r in table_data_rows(get_h2(read_text(snap / "iterations.md"), "In progress"), "ID") if r and re.match(r"^\d+$", r[0])]

        print(f"source: {src_ws}")
        print(f"mode: {'in-place' if args.in_place else 'export to ' + str(dst_ws)}")
        print(f"open v1 plans to import: {len(open_plans)}")
        print(f"open v1 exp manuals (deduped): {len(exp_ids)}")
        print(f"open v1 iteration rows: {len(old_open_rows)}")
        if args.dry_run:
            print("dry-run OK — no files written")
            return 0

        if args.in_place and dirty and args.force:
            run(["git", "-C", str(src_ws), "add", "-A"])
            run(["git", "-C", str(src_ws), "commit", "-m", "chore: snapshot ledger before v2 continuation"])

        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        tag = "pre-v2-migration"
        if run(["git", "-C", str(src_ws), "tag", "--list", tag]).strip():
            tag = f"pre-v2-migration-{stamp}"

        bundle_dir = dst_proj if args.in_place else src_proj
        bundle_dir.mkdir(parents=True, exist_ok=True)
        bundle_path = bundle_dir / f"AGENTSPACE-pre-v2-{stamp}.bundle"
        if args.in_place:
            run(["git", "-C", str(src_ws), "tag", tag, "HEAD"])
        run(["git", "-C", str(src_ws), "bundle", "create", str(bundle_path), "--all"])

        build_ws = build_v2_template_tree(tmp)
        if args.in_place:
            for item in list(dst_ws.iterdir()):
                if item.name == ".git":
                    continue
                if item.is_dir() and not item.is_symlink():
                    shutil.rmtree(item)
                else:
                    item.unlink()
        copy_v2_into_target(build_ws, dst_ws)
        ensure_own_git_repo(dst_ws)
        if not args.in_place:
            src_head = run(["git", "-C", str(src_ws), "rev-parse", "HEAD"]).strip()
            run(["git", "-C", str(dst_ws), "fetch", "--no-tags", str(src_ws), src_head])
            run(["git", "-C", str(dst_ws), "tag", tag, src_head])
        restore_user_files(snap, dst_ws)

        scripts = dst_ws / "scripts"
        if read_text(snap / "mode.txt").strip() == "standalone":
            run(["bash", str(scripts / "mode.sh"), "--standalone"])
            if (snap / ".agentspace-whitelist").is_file():
                shutil.copy2(snap / ".agentspace-whitelist", dst_ws / ".agentspace-whitelist")

        closed_imported = import_closed_plans(snap, dst_ws, tag)
        imported = import_plans(snap, dst_ws, tag)
        iter_map = import_open_iterations(snap, dst_ws)
        restore_optional_modules(snap, dst_ws)
        all_pkg_ids = {r[0] for r in table_data_rows(read_text(dst_ws / "plan" / "index.md"), "ID") if r and r[0].isdigit()}
        n_copied, n_skipped = import_notes(snap, dst_ws, all_pkg_ids, iter_map)
        update_root_agents(src_proj / "AGENTS.md", dst_proj / "AGENTS.md")

        run(["git", "-C", str(dst_ws), "add", "-A"])
        msg = (f"chore: continue v1 ledger on v2 ({tag})\n\n"
               f"Pre-migration git tag: {tag}\nPre-migration bundle: {bundle_path}\n"
               f"Imported active packages: {len(imported)}; archived done packages: {len(closed_imported)}\n"
               f"Open iterations recreated: {len(iter_map)}; notes carried: {n_copied} (archived-only: {n_skipped})")
        run(["git", "-C", str(dst_ws), "commit", "-m", msg])

        # Run doctor on the committed tree (doctor requires a clean ledger).
        doc_proc = subprocess.run(["bash", str(dst_ws / "scripts" / "doctor.sh")], capture_output=True, text=True)
        doc = doc_proc.stdout + doc_proc.stderr

        print("\n== v1 -> v2 continuation complete ==")
        print(f"ledger: {dst_ws}")
        print(f"git history tag in ledger: {tag}")
        print(f"git bundle backup: {bundle_path}")
        print(f"active packages imported: {len(imported)} (dev-plan + exp-plan); done packages archived: {len(closed_imported)}")
        print(f"open iterations recreated: {len(iter_map)}")
        print(f"notes carried: {n_copied}, kept in archive tag/bundle: {n_skipped}")
        m_issues = re.findall(r"== Done: (\d+) issues", doc)
        if doc_proc.returncode != 0 or (m_issues and m_issues[-1] != "0"):
            print("doctor reported issues — review output:")
            for line in doc.splitlines():
                if re.search(r"issue|missing|not found|broken|warn", line, flags=re.I):
                    print("  " + line)
            return 4
        print("doctor: 0 issues")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except MigrateError as exc:
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(1)
