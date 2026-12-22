#!/usr/bin/env python3
"""Unified Python core for workspace state-transition scripts (stdlib only).

Verbs:
  start-plan <id> [--no-commit] [--json]
  add-plan-doc <id> <design|research|report> [--no-commit]
  register-module [--adopt] <name> [purpose] [--no-commit]
  revise-iteration <id> [--summary S] [--result R] --evidence E [--dry-run] [--no-commit]
  list-plans [--json]

Locking matches scripts/lib.sh `_as_lock_step`: `.scripts.lock` with `pid` is the
held critical-section marker, and an `fcntl.flock` mutex (on `.git/agentspace-lock`
or `.scripts-tmp.lock-mutex`) serializes acquire/reap/release mutations so Python
and bash writers never race on lock state. AS_LOCK_EXTERNAL=1 skips lock ownership
(used by outer transactions). --no-commit / AGENTSPACE_NO_AUTO_COMMIT=1 opts out of
path-scoped ledger auto-commits and prints the manual commit command instead.
"""

import datetime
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


def main():
    argv = sys.argv[1:]
    if len(argv) < 1 or argv[0] in ("-h", "--help"):
        sys.stderr.write("Usage: as.py <start-plan|add-plan-doc|register-module|revise-iteration|list-plans> ...\n")
        return 2 if argv and argv[0] not in ("-h", "--help") else 0
    verb = argv[0]
    rest = argv[1:]
    handlers = {
        "start-plan": verb_start_plan,
        "add-plan-doc": verb_add_plan_doc,
        "register-module": verb_register_module,
        "revise-iteration": verb_revise_iteration,
        "list-plans": verb_list_plans,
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
