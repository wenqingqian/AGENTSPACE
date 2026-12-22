#!/usr/bin/env python3
"""Unified Python core for workspace state-transition scripts (stdlib only).

Verbs:
  start-plan <id> [--no-commit] [--json]
  add-plan-doc <id> <design|research|report> [--no-commit]
  register-module [--adopt] <name> [purpose] [--no-commit]
  revise-iteration <id> [--summary S] [--result R] --evidence E [--dry-run] [--no-commit]
  list-plans [--json]
  new-note <title> --source <ref> --current <text> [--topic k] [--scope a,b] [--tags t] [--status active|unverified] [--supersedes note] [--details text] [--no-commit]
  verify-note <note> [--current S] [--topic k] [--scope a,b] [--tags t] [--supersedes note] [--no-commit]
  supersede-note <old> --by <new> [--no-commit]
  retract-note <note> --reason <why> [--no-commit]
  recall <query> [--limit N] [--include-unverified] [--include-archived] [--json]
  list-notes [--status S] [--json]
  note-check [--json] [--strict]

Locking matches scripts/lib.sh `_as_lock_step`: `.scripts.lock` with `pid` is the
held critical-section marker, and an `fcntl.flock` mutex (on `.git/agentspace-lock`
or `.scripts-tmp.lock-mutex`) serializes acquire/reap/release mutations so Python
and bash writers never race on lock state. AS_LOCK_EXTERNAL=1 skips lock ownership
(used by outer transactions). --no-commit / AGENTSPACE_NO_AUTO_COMMIT=1 opts out of
path-scoped ledger auto-commits and prints the manual commit command instead.
"""

import datetime
import hashlib
import math
import statistics
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True

AS_ROOT = Path(os.path.realpath(__file__)).parent.parent
SEC_TODO = "Todo"
SEC_REGISTERED = "Registered modules"
SEC_REGISTERED_LEGACY = "已注册模块"
SEC_PROGRESS = "In progress"
SEC_RECENT = "Recently done (last 10)"


def die(msg):
    sys.stderr.write(f"error: {msg}\n")
    raise SystemExit(1)


def today():
    return datetime.date.today().isoformat()


def cell(value):
    return value.replace("|", "\\|").replace("\n", " ").replace("\t", " ").replace("\r", "")


def norm_id(value):
    if not value or not re.fullmatch(r"[0-9]+", value):
        die(f"Id must be numeric: {value}")
    return f"{int(value):04d}"


def read_text(path):
    return Path(path).read_text(encoding="utf-8")


def mutex_path():
    git_dir = AS_ROOT / ".git"
    if git_dir.is_dir():
        return git_dir / "agentspace-lock"
    return AS_ROOT / ".scripts-tmp.lock-mutex"


def _lock_step(mode):
    lock_dir = AS_ROOT / ".scripts.lock"
    mpath = mutex_path()
    stale_hours_s = os.environ.get("AS_LOCK_STALE_HOURS", "6")
    try:
        stale_hours = float(stale_hours_s)
    except ValueError:
        stale_hours = 6.0
    fd = os.open(str(mpath), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        if mode == "release":
            pid_path = lock_dir / "pid"
            try:
                recorded = pid_path.read_text(encoding="utf-8").strip()
            except OSError:
                recorded = ""
            if recorded == str(os.getpid()):
                shutil.rmtree(str(lock_dir), ignore_errors=True)
            return True

        for _ in range(2):
            try:
                os.mkdir(str(lock_dir))
            except FileExistsError:
                pass
            else:
                tmp_pid = lock_dir / f"pid.{os.getpid()}.tmp"
                tmp_pid.write_text(str(os.getpid()), encoding="utf-8")
                os.replace(str(tmp_pid), str(lock_dir / "pid"))
                return True

            pid_path = lock_dir / "pid"
            try:
                owner = pid_path.read_text(encoding="utf-8").strip()
            except OSError:
                owner = ""
            try:
                dir_mtime = os.stat(str(lock_dir)).st_mtime
            except OSError:
                continue
            now = time.time()
            stale = False
            if owner.isdigit():
                try:
                    os.kill(int(owner), 0)
                    alive = True
                except ProcessLookupError:
                    alive = False
                except PermissionError:
                    alive = True
                except OverflowError:
                    alive = False
                if not alive or (now - dir_mtime) > stale_hours * 3600.0:
                    stale = True
            elif (now - dir_mtime) > 300.0:
                stale = True
            if not stale:
                return False
            shutil.rmtree(str(lock_dir), ignore_errors=True)
        return False
    finally:
        fcntl.flock(fd, fcntl.LOCK_UN)
        os.close(fd)


class LockGuard:
    def __init__(self):
        self.tmpdir = None
        self.owns_lock = os.environ.get("AS_LOCK_EXTERNAL", "0") != "1"
        timeout_s = os.environ.get("AS_LOCK_TIMEOUT_SECONDS", "120")
        self.timeout = int(timeout_s) if timeout_s.isdigit() else 120

    def __enter__(self):
        if self.owns_lock:
            start = time.time()
            while not _lock_step("acquire"):
                if time.time() - start >= self.timeout:
                    die(f"as_lock: timed out after {self.timeout}s waiting for {AS_ROOT}/.scripts.lock")
                time.sleep(0.2)
        self.tmpdir = Path(tempfile.mkdtemp(prefix=".scripts-tmp.", dir=str(AS_ROOT)))
        return self

    def __exit__(self, exc_type, exc, tb):
        if self.tmpdir is not None:
            shutil.rmtree(str(self.tmpdir), ignore_errors=True)
            self.tmpdir = None
        if self.owns_lock:
            try:
                _lock_step("release")
            except Exception:
                pass
        return False


def atomic_write(path, text):
    path = Path(path)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".as-tmp.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        if path.exists():
            shutil.copymode(str(path), tmp)
        os.replace(tmp, str(path))
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def git_out(args, cwd=None, timeout=30):
    try:
        p = subprocess.run(["git"] + args, cwd=str(cwd or AS_ROOT), capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip()
    except Exception:
        return 1, ""


def commit_hint(msg, paths):
    joined = " ".join(paths)
    print("Next [MUST]: ledger-commit now (content work above rides the same commit) —")
    print(f'  git -C "{AS_ROOT}" add -A -- {joined} && git -C "{AS_ROOT}" commit -m "{msg}" -- {joined}')


def commit_transition(msg, paths, no_commit=False):
    if no_commit or os.environ.get("AS_NO_COMMIT", "") == "1" or os.environ.get("AGENTSPACE_NO_AUTO_COMMIT", "") == "1":
        commit_hint(msg, paths)
        return
    if not (AS_ROOT / ".git").exists():
        commit_hint(msg, paths)
        return
    rc, top = git_out(["rev-parse", "--show-toplevel"])
    if rc != 0 or not top or os.path.realpath(top) != str(AS_ROOT):
        commit_hint(msg, paths)
        return
    rels = []
    for p in paths:
        s = str(p)
        prefix = str(AS_ROOT) + "/"
        if s.startswith(prefix):
            s = s[len(prefix):]
        rels.append(s)
    filtered = []
    for p in rels:
        if os.path.exists(str(AS_ROOT / p)):
            filtered.append(p)
            continue
        _, ls_idx = git_out(["ls-files", "--", p])
        if ls_idx:
            filtered.append(p)
            continue
        _, ls_head = git_out(["ls-tree", "--name-only", "HEAD", "--", p])
        if ls_head:
            filtered.append(p)
    if not filtered:
        print("ledger: no commitable paths for this transition")
        return
    if subprocess.run(["git", "-C", str(AS_ROOT), "add", "-A", "--"] + filtered,
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0:
        sys.stderr.write("warning: could not stage transition paths — commit manually:\n")
        commit_hint(msg, paths)
        return
    diff_rc = subprocess.run(["git", "-C", str(AS_ROOT), "diff", "--quiet", "HEAD", "--"] + filtered,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    if diff_rc == 0:
        print("ledger: no changes at transition paths to commit")
        return
    if subprocess.run(["git", "-C", str(AS_ROOT), "commit", "-q", "-m", msg, "--"] + filtered,
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
        _, sha = git_out(["rev-parse", "--short", "HEAD"])
        print(f"ledger committed: {sha or 'committed'} {msg}")
    else:
        sys.stderr.write("warning: ledger auto-commit failed — commit manually:\n")
        commit_hint(msg, paths)


def split_unescaped(line):
    return line.replace("\\|", "\x1f").split("|")


def join_row(fields):
    return "|".join(fields).replace("\x1f", "\\|")


def row_match_re(row_id):
    return re.compile(r"^\| *" + re.escape(row_id) + r" *\|")


def row_cell(path, row_id, col):
    p = Path(path)
    if not p.is_file():
        return ""
    rx = row_match_re(row_key(row_id))
    for raw in read_text(p).splitlines():
        line = raw.rstrip("\r")
        if rx.match(line):
            fields = split_unescaped(line)
            if 1 <= col <= len(fields):
                return fields[col - 1].strip(" ").replace("\x1f", "\\|")
            return ""
    return ""


def row_key(value):
    if not re.fullmatch(r"[0-9]+", str(value)):
        die(f"as_row_key: id must be numeric: {value}")
    return f"{int(value):04d}"


def set_row_cells(path, row_id, err_msg, updates):
    p = Path(path)
    text = read_text(p)
    rx = row_match_re(row_key(row_id))
    lines = text.splitlines()
    found = False
    for i, raw in enumerate(lines):
        line = raw.rstrip("\r")
        if rx.match(line):
            fields = split_unescaped(line)
            for col_str, val in updates.items():
                col = int(col_str)
                if 1 <= col <= len(fields):
                    fields[col - 1] = f" {val} "
            lines[i] = join_row(fields)
            found = True
            break
    if not found:
        die(err_msg)
    atomic_write(p, "\n".join(lines) + ("\n" if text.endswith("\n") else ""))


def insert_row(path, section, row):
    p = Path(path)
    text = read_text(p)
    lines = text.splitlines()
    in_sec = False
    inserted = False
    out = []
    for raw in lines:
        line = raw.rstrip("\r")
        if re.match(r"^## " + re.escape(section) + r"\s*$", line):
            in_sec = True
            out.append(raw)
            continue
        if line.startswith("## "):
            in_sec = False
        if in_sec and not inserted and re.match(r"^\|[ :|-]+\|\s*$", line):
            out.append(raw)
            out.append(row)
            inserted = True
            continue
        out.append(raw)
    if not inserted:
        die(f'the "## {section}" table in {p} has no header separator row or section missing — repair and re-run (nothing was written)')
    atomic_write(p, "\n".join(out) + ("\n" if text.endswith("\n") else ""))


def append_to_section(path, section, line_text):
    p = Path(path)
    text = read_text(p)
    lines = text.splitlines()
    h = None
    for i, l in enumerate(lines):
        if l.rstrip() == f"## {section}":
            h = i
            break
    if h is None:
        die(f"Section not found: ## {section} ({p})")
    end = len(lines)
    for j in range(h + 1, len(lines)):
        if lines[j].startswith("## "):
            end = j
            break
    body = list(lines[h + 1:end])
    while body and body[-1].strip() == "":
        body.pop()
    body.append(line_text)
    new_lines = lines[:h + 1] + body + [""] + lines[end:]
    atomic_write(p, "\n".join(new_lines) + "\n")


def fill_template(src, dst, mapping):
    text = read_text(src)
    for key in ("ID", "TITLE", "DATE", "PLAN_ID", "NAME", "PURPOSE"):
        text = text.replace("{{" + key + "}}", mapping.get(key, ""))
    Path(dst).write_text(text, encoding="utf-8")


def find_todo_pkg(plan_id):
    todo = AS_ROOT / "plan" / "todo"
    matches = [d for d in sorted(todo.glob(f"{plan_id}-*")) if d.is_dir()] if todo.is_dir() else []
    if len(matches) > 1:
        die(f"multiple todo packages exist for plan:{plan_id}")
    return matches[0] if matches else None


def require_module(entry, name):
    edition = ""
    ag = AS_ROOT / "AGENTS.md"
    if ag.is_file():
        in_ed = False
        for line in read_text(ag).splitlines():
            s = line.rstrip()
            if re.match(r"^## agentspace edition\s*$", s):
                in_ed = True
                continue
            if in_ed and s.strip():
                edition = s
                break
    if edition == "light":
        if not ((AS_ROOT / "iterations.md").is_file() and (AS_ROOT / "notes.md").is_file() and (AS_ROOT / "handoff").is_dir()):
            die(f"{name} module is not available in a light workspace (plan module only); run /agentspace-update to expand to the full workspace first")
    if not (AS_ROOT / entry).exists():
        die(f"{name} module is not initialized in this workspace (light init — plan module only); run /agentspace-update to expand to the full workspace first")


def run_plan_check(args):
    script = AS_ROOT / "scripts" / "plan-check.py"
    return subprocess.run([sys.executable or "python3", str(script)] + args,
                          capture_output=True, text=True)


def verb_start_plan(args):
    if len(args) < 1:
        die("Usage: start-plan.sh <id> [--no-commit]")
    no_commit = "--no-commit" in args[1:]
    json_out = "--json" in args[1:]
    pid_arg = args[0]
    pid = norm_id(pid_arg)
    with LockGuard():
        pkg = find_todo_pkg(pid)
        if pkg is None:
            die(f"plan:{pid} does not exist in plan/todo/")
        expected = row_cell(AS_ROOT / "plan/index.md", pid, 9)
        if expected not in ("-", ""):
            die(f"plan:{pid} is already activated (contract hash present)")
        prog_lines = read_text(pkg / "progress.md").splitlines()
        if "status: todo" not in prog_lines:
            die(f"plan:{pid} progress status is not todo — start only a new todo package")
        chk = run_plan_check(["validate", str(AS_ROOT), str(pkg), "--phase", "ready"])
        if chk.returncode != 0:
            sys.stderr.write(chk.stdout + chk.stderr)
            die(f"plan:{pid} failed ready validation")
        date = today()
        hsh_p = run_plan_check(["hash", str(pkg / "plan.md")])
        if hsh_p.returncode != 0:
            sys.stderr.write(hsh_p.stderr)
            die(f"plan:{pid} could not hash plan.md")
        hsh = hsh_p.stdout.strip()
        sp = run_plan_check(["set-progress", str(pkg / "progress.md"), "active", date])
        if sp.returncode != 0:
            sys.stderr.write(sp.stderr)
            die(f"plan:{pid} could not update progress.md status")
        set_row_cells(AS_ROOT / "plan.md", pid, f"plan.md Todo row missing plan:{pid}", {5: "active"})
        set_row_cells(AS_ROOT / "plan/index.md", pid, f"plan/index.md row missing plan:{pid}", {5: "active", 9: hsh})

        rel_pkg = pkg.relative_to(AS_ROOT).as_posix()
        if not json_out:
            print(f"plan:{pid} active — plan.md pinned at {hsh}")
            print("plan.md is now user-owned and read-only to the agent; propose changes in progress.md.")
        commit_transition(f"plan: start {pid}", ["plan.md", "plan/index.md", rel_pkg], no_commit=no_commit)
        if json_out:
            print(json.dumps({"id": pid, "status": "active", "sha256": hsh, "package": rel_pkg}, ensure_ascii=False))


def verb_add_plan_doc(args):
    rest = [a for a in args if a != "--no-commit"]
    no_commit = len(rest) != len(args)
    if len(rest) != 2 or rest[1] not in ("design", "research", "report"):
        die("Usage: add-plan-doc.sh <id> <design|research|report>")
    pid = norm_id(rest[0])
    doc = rest[1]
    with LockGuard():
        matches = []
        for sub in ("todo", "done"):
            base = AS_ROOT / "plan" / sub
            if base.is_dir():
                matches.extend(d for d in sorted(base.glob(f"{pid}-*")) if d.is_dir())
        if len(matches) > 1:
            die(f"multiple packages exist for plan:{pid}")
        if not matches:
            die(f"plan:{pid} does not exist")
        pkg = matches[0]
        target = pkg / f"{doc}.md"
        if target.exists():
            die(f"plan:{pid} already has {doc}.md")
        kind = ""
        for line in read_text(pkg / "plan.md").splitlines():
            if line.startswith("kind: "):
                kind = line[len("kind: "):].strip()
                break
        if not kind:
            die(f"plan:{pid} plan.md has no kind")
        schema = json.loads(read_text(AS_ROOT / "templates" / "plan-schema.json"))
        if kind not in schema["kinds"]:
            die(f"plan:{pid} has unknown plan kind: {kind}")
        if doc == "design":
            tname = schema["optional_docs"]["design.md"]["template"]
        elif doc == "research":
            tname = schema["optional_docs"]["research.md"]["template"]
        else:
            tname = schema["kinds"][kind]["report_template"]
        tpath = AS_ROOT / "templates" / tname
        if not tpath.is_file():
            die(f"missing template: {tname}")
        fill_template(tpath, target, {"ID": pid, "DATE": today()})
        rel_pkg = pkg.relative_to(AS_ROOT).as_posix()
        print(f"{doc}.md added → {rel_pkg}/{doc}.md")
        commit_transition(f"plan: add {doc} to {pid}", [f"{rel_pkg}/{doc}.md"], no_commit=no_commit)


def register_section():
    reg = AS_ROOT / "register.md"
    if reg.is_file():
        lines = read_text(reg).splitlines()
        if "## 已注册模块" in lines and "## Registered modules" not in lines:
            return SEC_REGISTERED_LEGACY
    return SEC_REGISTERED


def module_registered(name, section):
    reg = AS_ROOT / "register.md"
    if not reg.is_file():
        die(f"as_module_registered: missing file: {reg}")
    in_sec = False
    for raw in read_text(reg).splitlines():
        line = raw.rstrip("\r")
        if re.match(r"^## " + re.escape(section) + r"\s*$", line):
            in_sec = True
            continue
        if line.startswith("## "):
            in_sec = False
        if in_sec and re.match(r"^ *\|", line):
            cells = line.split("|")
            if len(cells) > 2 and cells[1].strip() == name:
                # skip separator rows (all dashes/spaces)
                if not set(cells[1].strip()) <= {"-", ":", " "}:
                    if cells[1].strip() == name:
                        return True
    return False


def verb_register_module(args):
    mode = "create"
    rest = list(args)
    if rest and rest[0] == "--adopt":
        mode = "adopt"
        rest = rest[1:]
    no_commit = "--no-commit" in rest
    rest = [a for a in rest if a != "--no-commit"]
    if not rest or len(rest) > 2 or (mode == "create" and (len(rest) < 2 or not rest[1])):
        die('Usage: register-module.sh <name> "purpose" | --adopt <name> ["purpose"]')
    name = rest[0]
    purpose = rest[1] if len(rest) > 1 else ""
    if not re.match(r"^[a-z0-9][a-z0-9-]*$", name):
        die(f"Module name must be lowercase alphanumeric/hyphen: {name}")
    require_module("register.md", "register")
    date = today()
    rsec = register_section()
    if mode == "adopt":
        if not (AS_ROOT / f"{name}.md").exists() and not (AS_ROOT / name).exists():
            die(f"nothing to adopt: neither {name}.md nor {name}/ exists")
        if module_registered(name, rsec):
            die(f"module already registered: {name} (register.md carries its row)")
        if not purpose:
            purpose = "existing module (migration-adopted; see its entry file)"
        link = f"[{name}.md]({name}.md)" if (AS_ROOT / f"{name}.md").is_file() else "-"
        with LockGuard():
            insert_row(AS_ROOT / "register.md", rsec, f"| {name} | {cell(purpose)} | {link} | {date} |")
            print(f"Module adopted: {name} (registered without creating anything)")
            commit_transition(f"module: adopt {name}", ["register.md"], no_commit=no_commit)
            return
    if (AS_ROOT / f"{name}.md").exists() or (AS_ROOT / name).exists():
        die(f"Module already exists: {name} (use --adopt to register it)")
    with LockGuard():
        d = AS_ROOT / name
        d.mkdir(parents=True, exist_ok=True)
        (d / ".gitkeep").touch()
        fill_template(AS_ROOT / "templates/module-entry.md", AS_ROOT / f"{name}.md",
                      {"NAME": name, "PURPOSE": purpose, "DATE": date})
        insert_row(AS_ROOT / "register.md", rsec, f"| {name} | {cell(purpose)} | [{name}.md]({name}.md) | {date} |")
    print(f"Module registered: {name}.md + {name}/ (entry template needs what/when/how)")
    commit_transition(f"module: register {name}", ["register.md", f"{name}.md", f"{name}/.gitkeep"], no_commit=no_commit)


def verb_revise_iteration(args):
    rid = ""
    summary = ""
    result = ""
    evidence = ""
    dry = False
    have_summary = False
    have_result = False
    no_commit = False
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--summary":
            if i + 1 >= len(args):
                die("--summary needs a value")
            summary = args[i + 1]
            have_summary = True
            i += 2
        elif a == "--result":
            if i + 1 >= len(args):
                die("--result needs a value")
            result = args[i + 1]
            have_result = True
            i += 2
        elif a == "--evidence":
            if i + 1 >= len(args):
                die("--evidence needs a value")
            evidence = args[i + 1]
            i += 2
        elif a == "--dry-run":
            dry = True
            i += 1
        elif a == "--no-commit":
            no_commit = True
            i += 1
        elif a in ("-h", "--help"):
            die('Usage: revise-iteration.sh <id> [--summary "…"] [--result "…"] --evidence <source> [--dry-run]')
        else:
            if rid:
                die(f"unknown argument: {a}")
            rid = a
            i += 1
    if not rid:
        die('Usage: revise-iteration.sh <id> [--summary "…"] [--result "…"] --evidence <source> [--dry-run]')
    rid = norm_id(rid)
    if not have_summary and not have_result:
        die("at least one of --summary / --result is required")
    if not evidence:
        die("--evidence is required (sha / path:line / document)")

    readme = AS_ROOT / "iterations" / f"iteration_{rid}" / "readme.md"
    iidx = AS_ROOT / "iterations/index.md"
    its = AS_ROOT / "iterations.md"
    if not readme.is_file():
        die(f"iteration_{rid} does not exist")
    if not iidx.is_file():
        die("iterations/index.md is missing")
    if not its.is_file():
        die("iterations.md is missing")

    state = row_cell(iidx, rid, 5)
    if not state:
        die(f"iteration_{rid} not found in iterations/index.md")
    if have_result and state == "in progress":
        die(f"iteration_{rid} is still in progress — close it first; the In progress table has no Result column")

    h1 = ""
    for line in read_text(readme).splitlines():
        if line.startswith("# iteration_"):
            h1 = re.sub(r"^# iteration_[0-9]+[ \t]+", "", line).rstrip()
            break
    section = ""
    cur_sec = ""
    for line in read_text(its).splitlines():
        if line.startswith("## "):
            cur_sec = line
        if row_match_re(rid).match(line):
            section = cur_sec
            break
    if not section:
        die(f"iteration_{rid} not found in iterations.md")
    if have_summary and h1 and summary != h1:
        sys.stderr.write(f'note: --summary differs from the readme H1 ("{h1}"); the readme stays the source of truth\n')

    summary_cell = cell(summary)
    result_cell = cell(result)
    cur_summary = row_cell(iidx, rid, 4)
    cur_result = row_cell(iidx, rid, 8)

    parts = []
    if have_summary:
        parts.append(f"summary -> {summary}")
    if have_result:
        parts.append(f"result -> {result}")
    correction = f"- {today()} corrected: {'; '.join(parts)} (evidence: {evidence})"

    same = True
    if have_summary and cur_summary != summary_cell:
        same = False
    if have_result and cur_result != result_cell:
        same = False
    if correction in read_text(readme).splitlines() and same:
        print("nothing")
        return
    if dry:
        print(f"DRY-RUN iteration_{rid}: {'; '.join(parts)}")
        return

    with LockGuard():
        if have_summary and cur_summary != summary_cell:
            set_row_cells(iidx, rid, f"iterations/index.md missing iteration_{rid}", {4: summary_cell})
            set_row_cells(its, rid, f"iterations.md missing iteration_{rid}", {4: summary_cell})
        if have_result and cur_result != result_cell:
            set_row_cells(iidx, rid, f"iterations/index.md missing iteration_{rid}", {8: result_cell})
            if section.startswith("## Recently done"):
                set_row_cells(its, rid, f"iterations.md missing iteration_{rid}", {5: result_cell})
            else:
                die(f"iteration_{rid} is not in the Recently done table but has a Result — close it first")
        if "## Log" in read_text(readme).splitlines():
            append_to_section(readme, "Log", correction)
        else:
            old = read_text(readme)
            atomic_write(readme, old + f'> correction: {today()} corrected: {"; ".join(parts)} (evidence: {evidence})\n')

    print(f"revised iteration_{rid}: {'; '.join(parts)}")
    commit_transition(f"iteration: revise {rid}", ["iterations.md", "iterations/index.md", f"iterations/iteration_{rid}/readme.md"],
                      no_commit=no_commit)


def verb_list_plans(args):
    json_out = "--json" in args
    items = []
    for sub in ("todo", "done"):
        base = AS_ROOT / "plan" / sub
        if not base.is_dir():
            continue
        for pkg in sorted(base.iterdir()):
            if not pkg.is_dir() or not re.match(r"^\d{4,}-", pkg.name):
                continue
            pid = pkg.name.split("-")[0]
            kind = ""
            title = ""
            pfile = pkg / "plan.md"
            if pfile.is_file():
                for line in read_text(pfile).splitlines():
                    if line.startswith("kind: ") and not kind:
                        kind = line[len("kind: "):].strip()
                    if line.startswith("# ") and not title:
                        title = re.sub(r"^#\s*(plan:[0-9]+\s*—?\s*)?", "", line).strip()
            st = ""
            pfile2 = pkg / "progress.md"
            if pfile2.is_file():
                for line in read_text(pfile2).splitlines():
                    if line.startswith("status:"):
                        st = line[len("status:"):].strip()
                        break
            items.append({"id": pid, "kind": kind, "status": st, "title": title,
                          "path": pkg.relative_to(AS_ROOT).as_posix()})
    if json_out:
        print(json.dumps({"plans": items}, ensure_ascii=False))
    else:
        for it in items:
            print(f"{it['id']} {it['kind']} {it['status']} {it['title']}")



RUN_STATUSES = ("keep", "discard", "crash", "timeout", "invalid")


def _reject_const(x):
    raise ValueError(f"non-finite JSON constant not allowed: {x}")


def plan_pkg_for(plan_arg):
    pid = norm_id(plan_arg)
    pkg = find_todo_pkg(pid)
    if pkg is None:
        done = AS_ROOT / "plan" / "done"
        matches = [d for d in sorted(done.glob(f"{pid}-*")) if d.is_dir()] if done.is_dir() else []
        if len(matches) > 1:
            die(f"multiple done packages exist for plan:{pid}")
        pkg = matches[0] if matches else None
    if pkg is None:
        die(f"plan:{pid} package not found under plan/todo or plan/done")
    return pid, pkg


def load_runs(path):
    runs = []
    if not Path(path).exists():
        return runs
    lines = read_text(path).splitlines()
    for idx, line in enumerate(lines, 1):
        if not line.strip():
            continue
        try:
            obj = json.loads(line, parse_constant=_reject_const)
        except Exception as exc:
            die(f"{Path(path).name} line {idx} is not valid JSON ({exc}) — refusing to touch corrupt ledger")
        if not isinstance(obj, dict) or not isinstance(obj.get("run_id"), str) or obj.get("status") not in RUN_STATUSES:
            die(f"{Path(path).name} line {idx} missing valid run_id or status — refusing to touch corrupt ledger")
        runs.append(obj)
    return runs


def host_head_sha():
    rc, out = git_out(["rev-parse", "HEAD"], cwd=AS_ROOT.parent, timeout=5)
    return out if rc == 0 and out else None


def parse_metrics_json(raw):
    if raw is None:
        die("--metrics is required (JSON object of numeric metric values)")
    try:
        obj = json.loads(raw, parse_constant=_reject_const)
    except Exception as exc:
        die(f"--metrics is not valid finite JSON: {exc}")
    if not isinstance(obj, dict) or not obj:
        die("--metrics must be a non-empty JSON object")
    for k, v in obj.items():
        if not isinstance(k, str) or not k.strip() or isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v):
            die(f"--metrics value for {k!r} must be a finite number")
    return obj


def next_run_id(runs):
    mx = 0
    for r in runs:
        m = re.fullmatch(r"R(\d+)", str(r.get("run_id", "")))
        if m:
            mx = max(mx, int(m.group(1)))
    return f"R{mx + 1}"


def format_run_for_round(rec):
    cfg = str(rec.get("config") or "").strip()
    if not cfg:
        cfg = f"sha256:{str(rec.get('config_hash') or '')[:12]}"
    change = str(rec.get("question") or rec.get("note") or "").strip() or rec["run_id"]
    pm = rec.get("primary_metric") or ""
    metrics = rec.get("metrics") or {}
    if pm and pm in metrics:
        res = f"{rec['status']}: {pm}={metrics[pm]}"
    else:
        res = str(rec.get("status"))
    ev = f"runs.jsonl {rec['run_id']}"
    if rec.get("result_commit"):
        ev += f" @ {str(rec['result_commit'])[:12]}"
    return "| " + " | ".join(cell(str(x)) for x in (rec["run_id"], change, cfg, res, ev)) + " |"


def render_rounds_in_pkg(pkg):
    progress = pkg / "progress.md"
    if not progress.is_file():
        return False
    text = read_text(progress)
    lines = text.splitlines()
    h = None
    for i, l in enumerate(lines):
        if l.rstrip() == "## Rounds":
            h = i
            break
    if h is None:
        return False
    end = len(lines)
    for j in range(h + 1, len(lines)):
        if lines[j].startswith("## "):
            end = j
            break
    sec_lines = lines[h:end]
    sep_idx = None
    for k, l in enumerate(sec_lines):
        if re.match(r"^\|[ :|-]+\|\s*$", l):
            sep_idx = k
            break
    if sep_idx is None:
        die(f"{progress}: Rounds table separator missing — refusing to render")
    head_part = sec_lines[:sep_idx + 1]
    runs = load_runs(pkg / "runs.jsonl")
    new_rows = [format_run_for_round(r) for r in runs]
    while head_part and head_part[-1].strip() != sec_lines[sep_idx] and head_part[-1].strip() == "":
        head_part.pop()
    new_sec = head_part + new_rows + [""]
    # keep a single blank line before following ## heading
    tail = lines[end:]
    new_lines = lines[:h] + new_sec + tail
    new_text = "\n".join(new_lines) + ("\n" if text.endswith("\n") else "")
    if new_text == text:
        return False
    atomic_write(progress, new_text)
    return True


def verb_record_run(args):
    import hashlib
    pid_arg = ""
    status = ""
    metrics_raw = None
    primary = ""
    question = ""
    config_text = ""
    config_file = ""
    hypothesis = None
    seed = None
    parent_commit = None
    result_commit = None
    duration = None
    note = ""
    run_id_arg = ""
    artifacts = []
    no_commit = False
    no_render = False
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--status", "--metrics", "--primary-metric", "--question", "--change", "--config", "--config-file",
                 "--hypothesis-id", "--seed", "--parent-commit", "--result-commit", "--duration", "--note", "--run-id"):
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            val = args[i + 1]
            if a == "--status":
                status = val
            elif a == "--metrics":
                metrics_raw = val
            elif a == "--primary-metric":
                primary = val
            elif a in ("--question", "--change"):
                question = val
            elif a == "--config":
                config_text = val
            elif a == "--config-file":
                config_file = val
            elif a == "--hypothesis-id":
                hypothesis = val
            elif a == "--seed":
                if not re.fullmatch(r"-?\d+", val):
                    die("--seed must be an integer")
                seed = int(val)
            elif a == "--parent-commit":
                parent_commit = val
            elif a == "--result-commit":
                result_commit = val
            elif a == "--duration":
                try:
                    duration = float(val)
                except ValueError:
                    die("--duration must be a number")
                if not math.isfinite(duration) or duration < 0:
                    die("--duration must be a non-negative finite number")
            elif a == "--note":
                note = val
            elif a == "--run-id":
                run_id_arg = val
            i += 2
            continue
        if a == "--artifact":
            if i + 1 >= len(args):
                die("--artifact needs a path")
            artifacts.append(args[i + 1])
            i += 2
            continue
        if a == "--no-commit":
            no_commit = True
            i += 1
            continue
        if a == "--no-render":
            no_render = True
            i += 1
            continue
        if not pid_arg:
            pid_arg = a
            i += 1
            continue
        die(f"unknown argument for record-run: {a}")

    if not pid_arg:
        die("Usage: record-run <plan-id> --status <s> --metrics '<json>' --primary-metric <name> [--note ...]")
    if status not in RUN_STATUSES:
        die(f"--status must be one of {'|'.join(RUN_STATUSES)}: {status}")
    metrics = parse_metrics_json(metrics_raw)
    if not primary or primary not in metrics:
        die(f"--primary-metric must name a key present in --metrics (got {primary!r})")
    note_clean = note.replace("\n", " ").replace("\r", " ").strip()
    if not note_clean:
        die("--note is required (one-line lesson, config summary or failure signature)")
    if hypothesis is not None and hypothesis and not re.fullmatch(r"H\d+", hypothesis):
        die(f"--hypothesis-id must match H-N: {hypothesis}")
    if run_id_arg and not re.fullmatch(r"R\d+", run_id_arg):
        die(f"--run-id must match R-N: {run_id_arg}")
    q_clean = (question or note_clean).replace("\n", " ").replace("\r", " ").strip()

    if config_file:
        cf = Path(config_file)
        if not cf.is_absolute():
            if not cf.is_file():
                alt = Path.cwd() / config_file
                cf = alt if alt.is_file() else Path.cwd() / config_file
        if not cf.is_file():
            die(f"--config-file not found: {config_file}")
        raw_cfg = cf.read_bytes()
        config_hash = hashlib.sha256(raw_cfg).hexdigest()
        if not config_text:
            config_text = cf.name
    else:
        raw_cfg = config_text.encode("utf-8")
        config_hash = hashlib.sha256(raw_cfg).hexdigest()

    pid, pkg = plan_pkg_for(pid_arg)
    art_entries = []
    for art in artifacts:
        cand = Path(art)
        if not cand.is_absolute():
            p_ws = AS_ROOT.parent / art
            p_pkg = pkg / art
            cand = p_ws if p_ws.exists() else (p_pkg if p_pkg.exists() else p_ws)
        if not cand.exists():
            die(f"--artifact path does not exist: {art}")
        real = cand.resolve()
        try:
            rel_ws = real.relative_to(AS_ROOT.resolve()).as_posix()
        except ValueError:
            die(f"--artifact must stay inside the workspace (AGENTSPACE/): {art}")
        sha = None
        if real.is_file():
            if real.stat().st_size > 5 * 1024 * 1024:
                die(f"--artifact file larger than 5 MB; record a summary hash instead: {art}")
            sha = hashlib.sha256(real.read_bytes()).hexdigest()
        elif not real.is_dir():
            die(f"--artifact is neither a regular file nor directory: {art}")
        art_entries.append({"path": rel_ws, "sha256": sha})

    if parent_commit is None:
        parent_commit = host_head_sha()
    if result_commit is None:
        result_commit = parent_commit

    runs_jsonl = pkg / "runs.jsonl"
    progress = pkg / "progress.md"
    rel_jsonl = runs_jsonl.relative_to(AS_ROOT).as_posix()
    rel_progress = progress.relative_to(AS_ROOT).as_posix()

    with LockGuard():
        runs = load_runs(runs_jsonl)
        run_id = run_id_arg or next_run_id(runs)
        if any(r.get("run_id") == run_id for r in runs):
            die(f"run_id already exists in {rel_jsonl}: {run_id}")
        rec = {
            "run_id": run_id,
            "plan_id": pid,
            "hypothesis_id": hypothesis or None,
            "parent_commit": parent_commit,
            "result_commit": result_commit,
            "config": config_text if config_text else None,
            "config_hash": config_hash,
            "seed": seed,
            "status": status,
            "metrics": metrics,
            "primary_metric": primary,
            "duration_s": duration,
            "artifacts": art_entries,
            "note": note_clean,
            "question": q_clean,
            "ts": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        }
        line = json.dumps(rec, ensure_ascii=False, sort_keys=True)
        # append-only single-line write guarded by flock on the file + workspace lock
        fd = os.open(str(runs_jsonl), os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            os.write(fd, (line + "\n").encode("utf-8"))
            os.fsync(fd)
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)
        changed_progress = False if no_render else render_rounds_in_pkg(pkg)
        print(f"{run_id} recorded ({status}, {primary}={metrics[primary]}) → {rel_jsonl}")
        commit_paths = [rel_jsonl] + ([rel_progress] if changed_progress else [])
        commit_transition(f"run: record {run_id} for plan:{pid}", commit_paths, no_commit=no_commit)


def filter_metric_runs(runs, metric_name):
    out = []
    for r in runs:
        v = (r.get("metrics") or {}).get(metric_name)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
            out.append((r, float(v)))
    return out


def resolve_metric(runs, metric_name):
    if metric_name:
        return metric_name
    for r in reversed(runs):
        pm = r.get("primary_metric")
        if isinstance(pm, str) and pm:
            return pm
    return None


def verb_list_runs(args):
    rest = []
    status_filter = ""
    json_out = False
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--status":
            if i + 1 >= len(args):
                die("--status needs a value")
            status_filter = args[i + 1]
            if status_filter not in RUN_STATUSES:
                die(f"--status must be one of {'|'.join(RUN_STATUSES)}")
            i += 2
        elif a == "--json":
            json_out = True
            i += 1
        elif not rest:
            rest.append(a)
            i += 1
        else:
            die(f"unknown argument for list-runs: {a}")
    if not rest:
        die("Usage: list-runs <plan-id> [--status <s>] [--json]")
    pid, pkg = plan_pkg_for(rest[0])
    runs = load_runs(pkg / "runs.jsonl")
    if status_filter:
        runs = [r for r in runs if r.get("status") == status_filter]
    if json_out:
        print(json.dumps({"plan_id": pid, "runs": runs}, ensure_ascii=False))
        return
    if not runs:
        print(f"no runs recorded for plan:{pid}")
        return
    for r in runs:
        pm = r.get("primary_metric") or ""
        val = (r.get("metrics") or {}).get(pm, "")
        print(f"{r['run_id']} {r['status']} {pm}={val} seed={r.get('seed')} note={r.get('note', '')}")


def verb_compare_runs(args):
    rest = []
    metric_name = ""
    direction = "higher"
    baseline_id = ""
    json_out = False
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--metric", "--direction", "--baseline"):
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            if a == "--metric":
                metric_name = args[i + 1]
            elif a == "--direction":
                direction = args[i + 1]
            else:
                baseline_id = args[i + 1]
            i += 2
        elif a == "--json":
            json_out = True
            i += 1
        elif not rest:
            rest.append(a)
            i += 1
        else:
            die(f"unknown argument for compare-runs: {a}")
    if not rest:
        die("Usage: compare-runs <plan-id> [--metric <name>] [--direction higher|lower] [--baseline <run_id>] [--json]")
    if direction not in ("higher", "lower"):
        die("--direction must be higher or lower")
    pid, pkg = plan_pkg_for(rest[0])
    runs = load_runs(pkg / "runs.jsonl")
    metric = resolve_metric(runs, metric_name)
    pairs = filter_metric_runs(runs, metric) if metric else []
    if not pairs or metric is None:
        if json_out:
            print(json.dumps({"plan_id": pid, "metric": metric, "runs": [], "best_run_id": None}, ensure_ascii=False))
        else:
            print(f"no runs with numeric metric available for plan:{pid}")
        return
    baseline = None
    if baseline_id:
        for r, v in pairs:
            if r["run_id"] == baseline_id:
                baseline = v
                break
        if baseline is None:
            die(f"--baseline run not found with metric {metric}: {baseline_id}")
    else:
        baseline = pairs[0][1]
    sign = 1.0 if direction == "higher" else -1.0
    vals = [v for _, v in pairs]
    best_val = (max if direction == "higher" else min)(vals)
    best_ids = [r["run_id"] for r, v in pairs if v == best_val]
    rows_out = []
    for r, v in pairs:
        rows_out.append({"run_id": r["run_id"], "status": r["status"], "value": v,
                         "delta_vs_baseline": (v - baseline) * sign, "seed": r.get("seed")})
    summary = {
        "plan_id": pid, "metric": metric, "direction": direction,
        "count": len(pairs), "mean": statistics.mean(vals),
        "std": statistics.pstdev(vals) if len(vals) > 1 else 0.0,
        "min": min(vals), "max": max(vals),
        "baseline_value": baseline, "best_value": best_val, "best_run_ids": best_ids,
        "runs": rows_out,
    }
    if json_out:
        print(json.dumps(summary, ensure_ascii=False))
        return
    print(f"metric={metric} direction={direction} count={len(pairs)} mean={summary['mean']:.6g} std={summary['std']:.6g} best={best_val:.6g} ({', '.join(best_ids)})")
    for row in rows_out:
        print(f"  {row['run_id']} {row['status']} value={row['value']:.6g} delta_vs_baseline={row['delta_vs_baseline']:+.6g}")


def verb_check_decision(args):
    rest = []
    baseline_id = ""
    metric_name = ""
    direction = "higher"
    min_seeds = 1
    min_delta = 0.0
    json_out = False
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--baseline", "--metric", "--direction", "--min-seeds", "--min-delta"):
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            val = args[i + 1]
            if a == "--baseline":
                baseline_id = val
            elif a == "--metric":
                metric_name = val
            elif a == "--direction":
                direction = val
            elif a == "--min-seeds":
                if not val.isdigit() or int(val) < 1:
                    die("--min-seeds must be a positive integer")
                min_seeds = int(val)
            else:
                try:
                    min_delta = float(val)
                except ValueError:
                    die("--min-delta must be a number")
                if not math.isfinite(min_delta):
                    die("--min-delta must be finite")
            i += 2
        elif a == "--json":
            json_out = True
            i += 1
        elif not rest:
            rest.append(a)
            i += 1
        else:
            die(f"unknown argument for check-decision: {a}")
    if not rest or not baseline_id:
        die("Usage: check-decision <plan-id> --baseline <run_id> [--metric <name>] [--direction higher|lower] [--min-seeds N] [--min-delta X] [--json]")
    if direction not in ("higher", "lower"):
        die("--direction must be higher or lower")
    pid, pkg = plan_pkg_for(rest[0])
    runs = load_runs(pkg / "runs.jsonl")
    metric = resolve_metric(runs, metric_name)
    reasons = []
    base_val = None
    base_idx = None
    for idx, r in enumerate(runs):
        if r.get("run_id") == baseline_id:
            base_idx = idx
            v = (r.get("metrics") or {}).get(metric) if metric else None
            if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
                base_val = float(v)
            break
    candidates = []
    cand_seeds = set()
    if base_idx is not None and metric:
        for r in runs[base_idx + 1:]:
            if r.get("status") != "keep":
                continue
            v = (r.get("metrics") or {}).get(metric)
            if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
                candidates.append((r["run_id"], float(v)))
                if r.get("seed") is not None:
                    cand_seeds.add(r.get("seed"))
    verdict = "inconclusive"
    cand_mean = None
    cand_std = None
    delta = None
    sign = 1.0 if direction == "higher" else -1.0
    if metric is None:
        reasons.append("no metric specified or present on baseline runs")
    elif base_val is None:
        reasons.append(f"baseline run {baseline_id} not found or lacks numeric metric {metric}")
    elif not candidates:
        reasons.append(f"no keep runs after baseline {baseline_id} carrying numeric metric {metric}")
    else:
        vals = [v for _, v in candidates]
        cand_mean = statistics.mean(vals)
        cand_std = statistics.pstdev(vals) if len(vals) > 1 else 0.0
        delta = (cand_mean - base_val) * sign
        eff_seeds = len(cand_seeds) if cand_seeds else len(vals)
        if eff_seeds < min_seeds:
            verdict = "inconclusive"
            reasons.append(f"candidate seed/sample count {eff_seeds} below required min_seeds {min_seeds}")
        elif delta >= min_delta and delta > 0:
            verdict = "adopt"
            reasons.append(f"candidate mean improves over baseline by {delta:.6g} (>= min_delta {min_delta}) across {eff_seeds} sample(s)/seed(s)")
        elif delta < 0:
            verdict = "reject"
            reasons.append(f"candidate mean is worse than baseline by {abs(delta):.6g}")
        else:
            verdict = "inconclusive"
            reasons.append(f"improvement {delta:.6g} below required min_delta {min_delta}; rerun with more seeds or different change")
    out = {
        "plan_id": pid, "metric": metric, "direction": direction, "verdict": verdict,
        "baseline_run_id": baseline_id, "baseline_value": base_val,
        "candidate_run_ids": [rid for rid, _ in candidates],
        "candidate_mean": cand_mean, "candidate_std": cand_std, "delta": delta,
        "min_seeds": min_seeds, "min_delta": min_delta, "reasons": reasons,
        "note": "recommendation only — final decision stays with the user",
    }
    if json_out:
        print(json.dumps(out, ensure_ascii=False))
        return
    print(f"verdict: {verdict} (metric={metric} direction={direction} baseline={base_val} candidate_mean={cand_mean} delta={delta})")
    for rs in reasons:
        print(f"  - {rs}")


def verb_render_rounds(args):
    no_commit = "--no-commit" in args
    rest = [a for a in args if a != "--no-commit"]
    if len(rest) != 1:
        die("Usage: render-rounds <plan-id> [--no-commit]")
    pid, pkg = plan_pkg_for(rest[0])
    with LockGuard():
        changed = render_rounds_in_pkg(pkg)
    if changed:
        rel_progress = (pkg / "progress.md").relative_to(AS_ROOT).as_posix()
        print(f"Rounds rendered from runs.jsonl → {rel_progress}")
        commit_transition(f"progress: render Rounds from runs for plan:{pid}", [rel_progress], no_commit=no_commit)
    else:
        print("runs table unchanged")



def _note_lib():
    sys.dont_write_bytecode = True
    sdir = str(Path(__file__).resolve().parent)
    if sdir not in sys.path:
        sys.path.insert(0, sdir)
    import note_lib
    return note_lib


def _note_flags(args, value_flags=(), bool_flags=()):
    opts = {}
    rest = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in value_flags:
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            key = a[2:].replace("-", "_")
            val = args[i + 1]
            if key == "supersedes":
                opts.setdefault(key, []).extend(x.strip() for x in val.split(",") if x.strip())
            else:
                opts[key] = val
            i += 2
        elif a in bool_flags:
            opts[a[2:].replace("-", "_")] = True
            i += 1
        elif a.startswith("-") and a != "-":
            die(f"unknown flag: {a}")
        else:
            rest.append(a)
            i += 1
    return rest, opts


def verb_new_note(args):
    rest, opts = _note_flags(
        args,
        value_flags=("--source", "--current", "--topic", "--scope", "--tags", "--status", "--slug", "--details", "--supersedes"),
        bool_flags=("--no-commit",),
    )
    if not rest:
        die('Usage: new-note <title> --source <ref> --current "<text>" [--topic k] [--scope a,b] [--status active|unverified] [--supersedes note]')
    title = " ".join(rest)
    nl = _note_lib()
    with LockGuard():
        base, status, paths = nl.verb_new_note_data(AS_ROOT, {
            "title": title, "current": opts.get("current", ""), "source": opts.get("source", ""),
            "status": opts.get("status", "active"), "topic": opts.get("topic", ""), "scope": opts.get("scope", ""),
            "tags": opts.get("tags", ""), "slug": opts.get("slug", ""), "details": opts.get("details", ""),
            "supersedes": opts.get("supersedes", []),
        })
    commit_transition(f"notes: add {base}", paths, no_commit=opts.get("no_commit", False))
    print(f"note created: notes/{base} (Status: {status}); notes.md rebuilt")


def verb_verify_note(args):
    rest, opts = _note_flags(
        args,
        value_flags=("--current", "--topic", "--scope", "--tags", "--supersedes"),
        bool_flags=("--no-commit",),
    )
    if len(rest) != 1:
        die('Usage: verify-note <note> [--current S] [--topic k] [--scope a,b] [--tags t] [--supersedes note] [--no-commit]')
    nl = _note_lib()
    with LockGuard():
        base, paths = nl.verb_verify_note_data(AS_ROOT, rest[0], opts)
    commit_transition(f"notes: verify {base}", paths, no_commit=opts.get("no_commit", False))
    print(f"note verified active: notes/{base} (Last verified {datetime.date.today().isoformat()}); notes.md rebuilt")


def verb_supersede_note(args):
    rest, opts = _note_flags(args, value_flags=("--by",), bool_flags=("--no-commit",))
    if len(rest) != 1 or not opts.get("by"):
        die("Usage: supersede-note <old> --by <new> [--no-commit]")
    nl = _note_lib()
    with LockGuard():
        old_base, _ = nl.resolve_note_arg(AS_ROOT, rest[0])
        new_base, _ = nl.resolve_note_arg(AS_ROOT, opts["by"])
        paths = nl.verb_supersede_data(AS_ROOT, rest[0], opts["by"])
    commit_transition(f"notes: supersede {old_base} by {new_base}", paths, no_commit=opts.get("no_commit", False))
    print(f"superseded: notes/{old_base} -> notes/{new_base} (old note kept for audit, excluded from default index)")


def verb_retract_note(args):
    rest, opts = _note_flags(args, value_flags=("--reason",), bool_flags=("--no-commit",))
    if len(rest) != 1:
        die("Usage: retract-note <note> --reason <why> [--no-commit]")
    nl = _note_lib()
    with LockGuard():
        base, paths = nl.verb_retract_data(AS_ROOT, rest[0], opts.get("reason", ""))
    commit_transition(f"notes: retract {base}", paths, no_commit=opts.get("no_commit", False))
    print(f"retracted: notes/{base} (file kept for audit, excluded from default index)")


def verb_recall(args):
    rest, opts = _note_flags(args, value_flags=("--limit",), bool_flags=("--include-unverified", "--include-archived", "--json"))
    if not rest:
        die('Usage: recall <query> [--limit N] [--include-unverified] [--include-archived] [--json]')
    limit = 5
    if "limit" in opts:
        if not str(opts["limit"]).isdigit() or int(opts["limit"]) < 1:
            die("--limit must be a positive integer")
        limit = int(opts["limit"])
    nl = _note_lib()
    results, used_fts5, admitted = nl.recall(
        AS_ROOT, " ".join(rest), limit=limit,
        include_unverified=bool(opts.get("include_unverified") or opts.get("include_archived")),
        include_archived=bool(opts.get("include_archived")),
    )
    if opts.get("json"):
        print(json.dumps({"backend": "fts5-bm25" if used_fts5 else "python-bm25", "admitted_pool": admitted, "results": results}, ensure_ascii=False, indent=2))
        return
    print(f"recall: {len(results)} hit(s) (verified active pool: {admitted}; backend: {'fts5-bm25' if used_fts5 else 'python-bm25'})")
    labels = {
        "active": "active",
        "unverified": "unverified — verify before applying",
        "stale": "stale — scope changed, verify before applying",
        "contested": "contested — unresolved conflict, do not apply",
        "superseded": "superseded — DO NOT APPLY, kept for history",
        "retracted": "retracted — DO NOT APPLY, withdrawn",
    }
    for i, r in enumerate(results, 1):
        print(f"{i}. [{labels.get(r['status'], r['status'])}] {r['title']} — {r['current']}")
        meta = f"   path: {r['file']} | source: {r['source']} | last verified: {r['last_verified'] or '-'} | effective status: {r['status']}"
        if r["topic"]:
            meta += f" | topic: {r['topic']}"
        print(meta)
        if r["status"] == "superseded" and r["superseded_by"]:
            print("   replaced by: " + ", ".join(r["superseded_by"]))
        if not r["admit"] and r["reasons"]:
            print("   note: " + "; ".join(r["reasons"][:2]))
    if not results:
        print('hint: default recall admits verified active notes only; use --include-unverified or --include-archived to inspect others, or run as.py list-notes.')


def verb_list_notes(args):
    _, opts = _note_flags(args, value_flags=("--status",), bool_flags=("--json",))
    nl = _note_lib()
    items = nl.list_note_dicts(AS_ROOT)
    want = (opts.get("status") or "").strip().lower()
    if want:
        items = [x for x in items if x["effective"] == want or x["status"] == want]
    if opts.get("json"):
        print(json.dumps(items, ensure_ascii=False, indent=2))
        return
    for r in items:
        print(f"{r['file']} | effective={r['effective']} declared={r['status'] or '-'} | verified={r['last_verified'] or '-'} | topic={r['topic'] or '-'} | {r['current']}")
    print(f"list-notes: {len(items)} note(s)")


def verb_note_check(args):
    _, opts = _note_flags(args, value_flags=(), bool_flags=("--json", "--strict"))
    nl = _note_lib()
    items = nl.list_note_dicts(AS_ROOT)
    counts = {}
    for r in items:
        counts[r["effective"]] = counts.get(r["effective"], 0) + 1
    non_default = [r for r in items if not r["admit"]]
    link_bad = [r for r in items if any(x.startswith(("broken ", "self ", "supersession cycle")) for x in r["reasons"])]
    warn_notes = [r for r in items if r["warnings"]]
    if opts.get("json"):
        print(json.dumps({"counts": counts, "excluded": non_default, "link_issues": link_bad, "warnings": warn_notes}, ensure_ascii=False, indent=2))
    else:
        summary = ", ".join(f"{k}={v}" for k, v in sorted(counts.items())) or "none"
        print(f"note-check: {len(items)} note(s) ({summary}); default-admitted={counts.get('active', 0)}")
        for r in non_default:
            why = "; ".join(r["reasons"]) or r["effective"]
            print(f"  [{r['effective']}] {r['file']}: {why}")
        for r in warn_notes:
            print(f"  [warning] {r['file']}: {'; '.join(r['warnings'])}")
        if non_default:
            print('next: re-check a note against current code then `as.py verify-note <note>`; replace wrong/old notes with `supersede-note <old> --by <new>` or `retract-note <note> --reason <why>`.')
    if opts.get("strict") and (counts.get("stale", 0) or counts.get("contested", 0) or link_bad):
        raise SystemExit(1)


def main():
    argv = sys.argv[1:]
    if len(argv) < 1 or argv[0] in ("-h", "--help"):
        sys.stderr.write("Usage: as.py <start-plan|add-plan-doc|register-module|revise-iteration|list-plans|record-run|list-runs|compare-runs|check-decision|render-rounds|new-note|verify-note|supersede-note|retract-note|recall|list-notes|note-check> ...\n")
        return 2 if argv and argv[0] not in ("-h", "--help") else 0
    verb = argv[0]
    rest = argv[1:]
    handlers = {
        "start-plan": verb_start_plan,
        "add-plan-doc": verb_add_plan_doc,
        "register-module": verb_register_module,
        "revise-iteration": verb_revise_iteration,
        "list-plans": verb_list_plans,
        "record-run": verb_record_run,
        "list-runs": verb_list_runs,
        "compare-runs": verb_compare_runs,
        "check-decision": verb_check_decision,
        "render-rounds": verb_render_rounds,
        "new-note": verb_new_note,
        "verify-note": verb_verify_note,
        "supersede-note": verb_supersede_note,
        "retract-note": verb_retract_note,
        "recall": verb_recall,
        "list-notes": verb_list_notes,
        "note-check": verb_note_check,
    }
    fn = handlers.get(verb)
    if fn is None:
        die(f"unknown as.py verb: {verb}")
    fn(rest)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:
        sys.stderr.write(f"error: as.py internal error: {exc}\n")
        sys.exit(1)
