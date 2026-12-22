#!/usr/bin/env python3
"""Lifecycle hook runtime for AGENTSPACE plugin packages.

Subcommands: pre-tool-use | session-start | stop
Reads one hook JSON payload on stdin. Denials (and the single Stop reminder)
exit 2 with stderr text and empty stdout; SessionStart context uses
hookSpecificOutput with hookEventName and additionalContext. Stop never commits
or edits files: it only nudges once per unchanged dirty ledger state and exits 0
when stop_hook_active is set. Any internal error allows the action (exit 0).
"""

import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

VIEW_FILES = {
    "plan.md",
    "plan/index.md",
    "iterations.md",
    "iterations/index.md",
    "notes.md",
    "register.md",
}
PKG_PLAN_RE = re.compile(r"^plan/(\d{4,}-[^/]+)/plan\.md$")
PKG_PLAN_LEGACY_RE = re.compile(r"^plan/(todo|done)/([^/]+)/plan\.md$")
ENVELOPE_RE = re.compile(r"^plan/\d{4,}-[^/]+/content/config/envelope\.json$")
OFF_ENV = ("AGENTSPACE_NO_HOOKS",)


def hooks_disabled_env():
    return any(os.environ.get(k, "").strip().lower() in ("1", "true", "yes", "on") for k in OFF_ENV)


def is_workspace(d):
    return (d / ".agentspace-version.json").is_file()


def find_workspace_for_path(target):
    for anc in (target.parent, *target.parents):
        if anc.name == "AGENTSPACE" and is_workspace(anc):
            return anc.resolve()
    return None


def find_workspace_from_cwd(cwd):
    p = Path(cwd)
    if is_workspace(p):
        return p.resolve()
    cand = p / "AGENTSPACE"
    if is_workspace(cand):
        return cand.resolve()
    for anc in p.parents:
        cand = anc / "AGENTSPACE"
        if is_workspace(cand):
            return cand.resolve()
    return None


def marker_disabled(ws):
    return (ws / ".agentspace-hooks-off").is_file()


def deny(reason):
    sys.stderr.write(reason.rstrip() + "\n")
    sys.exit(2)


def file_write_target(tool_name, tool_input):
    t = tool_name.lower()
    if t == "apply_patch":
        return None
    if any(k in t for k in ("edit", "write", "notebook")):
        for key in ("file_path", "path", "notebook_path", "filename"):
            val = tool_input.get(key)
            if isinstance(val, str) and val.strip():
                return val
    return None


def progress_status(pkg_dir):
    try:
        text = (pkg_dir / "progress.md").read_text(encoding="utf-8", errors="replace")[:2000]
    except OSError:
        return None
    m = re.search(r"^status:\s*([A-Za-z_-]+)\s*$", text, flags=re.M)
    return m.group(1).lower() if m else None


def index_parent_of(ws, pkg_dir_name):
    idx = ws / "plan" / "index.md"
    try:
        lines = idx.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return "-"
    cols = None
    target_id = pkg_dir_name.split("-")[0]
    for line in lines:
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", line)[1:-1]]
        if cells and cells[0] == "ID":
            cols = cells
            continue
        if cols and cells and re.fullmatch(r"0*" + re.escape(target_id), cells[0] or "x"):
            try:
                return cells[cols.index("Parent")] if "Parent" in cols else "-"
            except IndexError:
                return "-"
    return "-"


def check_file_write(cwd, target_str):
    target = Path(target_str)
    if not target.is_absolute():
        target = Path(cwd) / target
    try:
        resolved = target.resolve()
    except OSError:
        return
    ws = find_workspace_for_path(resolved)
    if ws is None or marker_disabled(ws):
        return
    rel = resolved.relative_to(ws).as_posix()
    if rel in VIEW_FILES:
        deny(
            f"AGENTSPACE/{rel} is maintained only by AGENTSPACE scripts. "
            "Use AGENTSPACE/scripts/ commands (or edit progress.md / plan package files allowed by the template rules) instead of direct file writes."
        )
    if ENVELOPE_RE.match(rel):
        deny(
            "AGENTSPACE envelope.json is script-managed and hash-sealed. "
            "Use scripts/as.py envelope-init / envelope-stop / envelope-resume instead of direct edits."
        )
    m = PKG_PLAN_RE.match(rel)
    if m:
        pkg = m.group(1)
        st = progress_status(ws / "plan" / pkg)
        par = index_parent_of(ws, pkg)
        if st != "todo" or par not in ("-", ""):
            deny(
                "This plan.md is pinned, closed or owned by a research-plan envelope. "
                "Record execution updates in progress.md; contract changes go through scripts/revise-plan.sh "
                "(and child plans are managed only by their owning research-plan)."
            )
    ml = PKG_PLAN_LEGACY_RE.match(rel)
    if ml:
        bucket, pkg = ml.group(1), ml.group(2)
        st = progress_status(ws / "plan" / bucket / pkg)
        if bucket == "done" or st != "todo":
            deny(
                "This plan.md is pinned or closed. Record execution updates in progress.md; "
                "contract changes need explicit user instruction naming the plan and section via scripts/revise-plan.sh."
            )


def strip_quoted(s):
    return re.sub(r'"(?:[^"\\]|\\.)*"|\'[^\']*\'', '""', s)


def git_subcommand_tokens(segment):
    try:
        tokens = shlex.split(segment)
    except ValueError:
        return None
    i = 0
    while i < len(tokens) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]):
        i += 1
    while i < len(tokens) and tokens[i] in ("sudo", "command", "time"):
        i += 1
    if i >= len(tokens) or os.path.basename(tokens[i]) != "git":
        return None
    i += 1
    repo_arg = None
    while i < len(tokens):
        tok = tokens[i]
        if tok == "-C" and i + 1 < len(tokens):
            repo_arg = tokens[i + 1]
            i += 2
            continue
        if tok.startswith("-C") and len(tok) > 2:
            repo_arg = tok[2:]
            i += 1
            continue
        if tok == "-c" and i + 1 < len(tokens):
            i += 2
            continue
        if tok.startswith("--git-dir") or tok.startswith("--work-tree"):
            i += 2 if "=" not in tok else 1
            continue
        if tok.startswith("-"):
            i += 1
            continue
        return tok, repo_arg
    return None


def registered_repo_bases(ws, repo_path):
    repos_file = ws / ".agentspace-repos"
    try:
        lines = repos_file.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return False
    try:
        target_real = Path(repo_path).resolve()
    except OSError:
        return False
    base = Path(os.path.realpath(str(ws.parent)))
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        p = Path(line)
        if not p.is_absolute():
            p = base / p
        try:
            reg = Path(os.path.realpath(str(p)))
        except OSError:
            continue
        if target_real == reg or reg in target_real.parents:
            return True
    return False


def check_git_commit(cwd, command):
    if not isinstance(command, str) or "git" not in command or "commit" not in command:
        return
    if "commit-check.sh" in command:
        return
    clean = strip_quoted(command)
    ws = find_workspace_from_cwd(cwd)
    if ws is None:
        for env_key in ("CLAUDE_PROJECT_DIR", "ZCODE_PROJECT_DIR"):
            hint = os.environ.get(env_key)
            if hint:
                ws = find_workspace_from_cwd(hint)
                if ws is not None:
                    break
    if ws is not None and marker_disabled(ws):
        return
    for seg in re.split(r"&&|\|\||[;|\n]", clean):
        parsed = git_subcommand_tokens(seg)
        if not parsed:
            continue
        sub, repo_arg = parsed
        if sub != "commit":
            continue
        repo_path = Path(cwd)
        if repo_arg:
            repo_path = Path(repo_arg)
            if not repo_path.is_absolute():
                repo_path = Path(cwd) / repo_path
        try:
            repo_real = repo_path.resolve()
        except OSError:
            continue
        if ws is not None and (repo_real == ws or ws in repo_real.parents):
            continue
        if ws is not None and registered_repo_bases(ws, repo_real):
            deny(
                "Commit bypass blocked: this repository is registered with AGENTSPACE. "
                "Run AGENTSPACE/scripts/commit-check.sh <repo> \"<message>\" (or commit-check.sh <repo> --commit \"<message>\") "
                "and commit only after it exits 0."
            )


def pre_tool_use(payload):
    tool_name = str(payload.get("tool_name") or "")
    ti = payload.get("tool_input")
    if not isinstance(ti, dict):
        return
    cwd = payload.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    target = file_write_target(tool_name, ti)
    if target:
        check_file_write(cwd, target)
        return
    t = tool_name.lower()
    if t in ("bash", "shell", "bash_command", "exec_command", "command") or "bash" in t or "shell" in t:
        cmd = ti.get("command") if isinstance(ti.get("command"), str) else ti.get("cmd")
        check_git_commit(cwd, cmd)


def read_first_line_under(text, heading, limit=140):
    lines = text.splitlines()
    in_sec = False
    for line in lines:
        s = line.strip()
        if s.startswith("## "):
            if in_sec:
                break
            if s[3:].strip() == heading:
                in_sec = True
            continue
        if in_sec and s.startswith("- "):
            body = s[2:].strip()
            if body and not body.startswith("<!--") and not body.startswith("None"):
                return body[:limit]
    return ""


def next_unchecked(text, limit=140):
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("- [ ] "):
            return s[6:].strip()[:limit]
    return ""


def run_quiet(argv, cwd, timeout=2):
    try:
        p = subprocess.run(argv, cwd=str(cwd), capture_output=True, text=True, timeout=timeout)
        return p.stdout.strip() if p.returncode == 0 else ""
    except Exception:
        return ""


def session_start(payload):
    cwd = payload.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    ws = find_workspace_from_cwd(cwd)
    if ws is None or marker_disabled(ws):
        return
    proj = ws.parent
    head_line = "AGENTSPACE post-compaction run card (read AGENTSPACE/AGENTS.md rules before state changes):" if payload.get("source") == "compact" else "AGENTSPACE session run card (read AGENTSPACE/AGENTS.md rules before state changes):"
    lines = [head_line]
    active_found = 0
    plan_root = ws / "plan"
    scan_dirs = []
    if plan_root.is_dir():
        scan_dirs.extend(d for d in sorted(plan_root.iterdir()) if d.is_dir() and re.match(r"^\d{4,}-", d.name))
    legacy_todo = plan_root / "todo"
    if not scan_dirs and legacy_todo.is_dir():
        scan_dirs.extend(d for d in sorted(legacy_todo.iterdir()) if d.is_dir())
    for pkg in scan_dirs:
        prog = pkg / "progress.md"
        if not prog.is_file():
            continue
        ptext = prog.read_text(encoding="utf-8", errors="replace")
        m_st = re.search(r"^status:\s*([A-Za-z_-]+)\s*$", ptext, flags=re.M)
        if not m_st or m_st.group(1).lower() != "active":
            continue
        pid = pkg.name.split("-")[0]
        h1 = ""
        kind = ""
        try:
            for l in (pkg / "plan.md").read_text(encoding="utf-8", errors="replace").splitlines():
                if l.startswith("kind: ") and not kind:
                    kind = l[6:].strip()
                if l.startswith("# "):
                    h1 = l[2:].strip()
                    break
        except OSError:
            pass
        lines.append(f"Active plan id {pid}{(' (' + kind + ')') if kind else ''}: {h1[:120] or pkg.name}")
        env_file = pkg / "content" / "config" / "envelope.json"
        if env_file.is_file():
            try:
                env = json.loads(env_file.read_text(encoding="utf-8"))
                lines.append(f"  Envelope: status={env.get('status', '?')} trials={env.get('usage', {}).get('trials_used', 0)}/{env.get('limits', {}).get('max_trials', '?')}")
            except Exception:
                pass
        cur = read_first_line_under(ptext, "Current state")
        nxt = next_unchecked(ptext)
        if cur:
            lines.append(f"  Current: {cur}")
        if nxt:
            lines.append(f"  Next task: {nxt}")
        active_found += 1
        if active_found >= 3:
            break
    if active_found == 0:
        lines.append("Active plans: none in plan/ with status active.")
    branch = run_quiet(["git", "rev-parse", "--abbrev-ref", "HEAD"], proj) or "unknown"
    sha = run_quiet(["git", "rev-parse", "--short", "HEAD"], proj) or "unknown"
    if (ws / ".git").exists():
        dirty = "yes" if run_quiet(["git", "status", "--porcelain"], ws, timeout=3) else "no"
    else:
        dirty = "no"
    lines.append(f"Host git: branch={branch} HEAD={sha}; ledger uncommitted changes={dirty}")
    card = "\n".join(lines)
    if len(card) > 1200:
        card = card[:1190] + "\n[truncated]"
    sys.stdout.write(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "SessionStart",
            "additionalContext": card,
        }
    }, ensure_ascii=False))


def stop(payload):
    active = payload.get("stop_hook_active", payload.get("stopHookActive", False))
    if active is True or (isinstance(active, str) and active.lower() in ("1", "true", "yes")):
        return
    cwd = payload.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.environ.get("ZCODE_PROJECT_DIR") or os.getcwd()
    ws = find_workspace_from_cwd(cwd)
    if ws is None or marker_disabled(ws) or not (ws / ".git").exists():
        return
    dirty_out = run_quiet(["git", "-C", str(ws), "status", "--porcelain", "--untracked-files=all"], ws, timeout=3)
    if not dirty_out:
        return
    dirty_lines = [l for l in dirty_out.splitlines() if l.strip()]
    head = run_quiet(["git", "-C", str(ws), "rev-parse", "HEAD"], ws, timeout=2) or "unborn"
    sig = hashlib.sha256(("\n".join([head] + sorted(dirty_lines))).encode("utf-8")).hexdigest()[:20]
    session_id = str(payload.get("session_id") or payload.get("sessionId") or "default")
    guard_key = hashlib.sha256(f"{ws}|{session_id}".encode("utf-8")).hexdigest()[:24]
    state_dir = Path(os.environ.get("AGENTSPACE_HOOK_STATE_DIR") or tempfile.gettempdir())
    guard_path = state_dir / f"agentspace-stop-{guard_key}.json"
    try:
        if guard_path.is_file() and json.loads(guard_path.read_text(encoding="utf-8")).get("sig") == sig:
            return
    except Exception:
        pass
    shown = ", ".join(l[3:].strip()[:40] for l in dirty_lines[:3])
    reason = (
        f"AGENTSPACE ledger has {len(dirty_lines)} uncommitted file(s) ({shown}). "
        "Transition scripts auto-commit their own paths; commit agent-edited ledger files "
        "(progress.md, notes, env.md) by path when they belong to finished work. "
        "If these edits are intentionally left uncommitted, say so briefly and finish."
    )
    try:
        state_dir.mkdir(parents=True, exist_ok=True)
        tmp = guard_path.with_suffix(f".{os.getpid()}.tmp")
        tmp.write_text(json.dumps({"sig": sig}), encoding="utf-8")
        os.replace(tmp, guard_path)
    except OSError:
        pass
    sys.stderr.write(reason + "\n")
    sys.exit(2)


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("pre-tool-use", "session-start", "stop"):
        return 0
    if hooks_disabled_env():
        return 0
    raw = sys.stdin.read()
    if not raw.strip():
        return 0
    try:
        payload = json.loads(raw)
    except Exception:
        return 0
    if not isinstance(payload, dict):
        return 0
    try:
        if sys.argv[1] == "pre-tool-use":
            pre_tool_use(payload)
        elif sys.argv[1] == "stop":
            stop(payload)
        else:
            session_start(payload)
    except SystemExit:
        raise
    except Exception:
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
