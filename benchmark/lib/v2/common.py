"""Shared utilities for Benchmark v2 (stdlib only; dev-only harness)."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

BENCH_ROOT = Path(__file__).resolve().parents[2]
REPO_ROOT = BENCH_ROOT.parent
RUN_TIMEOUT = BENCH_ROOT / "lib" / "run_with_timeout.py"
GIT_IDENTITY = ["-c", "user.name=Bench Bot", "-c", "user.email=bench@local"]


def write_json(path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp-json-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(obj, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
        os.replace(tmp, str(path))
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def read_json(path, default=None):
    try:
        with open(str(path), "r", encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def parse_json_stdout(text):
    text = (text or "").strip()
    if not text:
        return None
    try:
        return json.loads(text)
    except Exception:
        pass
    for line in reversed(text.splitlines()):
        s = line.strip()
        if s.startswith("{") or s.startswith("["):
            try:
                return json.loads(s)
            except Exception:
                continue
    return None


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(str(path), "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def expand_paths(root, rels):
    """Expand file or directory relative paths into sorted file paths (root-relative)."""
    root = Path(root)
    out = set()
    for rel in rels or []:
        p = root / rel
        if p.is_dir():
            for cur, _dirs, files in os.walk(str(p)):
                for fn in files:
                    if fn == ".DS_Store":
                        continue
                    full = Path(cur) / fn
                    out.add(full.relative_to(root).as_posix())
        elif p.is_file():
            out.add(p.relative_to(root).as_posix())
    return sorted(out)


def snapshot_files(root, rels):
    root = Path(root)
    return {rel: sha256_file(root / rel) for rel in expand_paths(root, rels)}


def check_hashes(root, hashes):
    root = Path(root)
    bad = []
    for rel, expected in (hashes or {}).items():
        p = root / rel
        if not p.is_file() or sha256_file(p) != expected:
            bad.append(rel)
    return sorted(bad)


def collect_contract_paths(root):
    root = Path(root)
    rels = []
    if (root / "contract.md").is_file():
        rels.append("contract.md")
    pdir = root / "AGENTSPACE" / "plan"
    if pdir.is_dir():
        for pkg in sorted(pdir.iterdir()):
            if pkg.is_dir() and pkg.name.split("-")[0].isdigit() and (pkg / "plan.md").is_file():
                rels.append((pkg / "plan.md").relative_to(root).as_posix())
    for bucket in ("todo", "done"):
        base = root / "AGENTSPACE" / "plan" / bucket
        if base.is_dir():
            for pkg in sorted(base.iterdir()):
                if pkg.is_dir() and (pkg / "plan.md").is_file():
                    rels.append((pkg / "plan.md").relative_to(root).as_posix())
    if (root / "AGENTSPACE" / "plan" / "index.md").is_file():
        rels.append("AGENTSPACE/plan/index.md")
    return rels


def run_timed(argv, cwd, timeout_s, log_path, err_path, result_path, env_extra=None):
    Path(log_path).parent.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["PYTHONHASHSEED"] = "0"
    if env_extra:
        env.update(env_extra)
    rc = subprocess.run(
        ["python3", str(RUN_TIMEOUT), "--timeout-seconds", str(timeout_s),
         "--stdout", str(log_path), "--stderr", str(err_path), "--result", str(result_path),
         "--cwd", str(cwd), "--"] + [str(a) for a in argv],
        env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
    ).returncode
    res = read_json(result_path) or {}
    if not res:
        res = {"exit_code": rc, "timed_out": False, "duration_seconds": None, "error": "timeout wrapper produced no result"}
    return res


def run_simple(argv, cwd=None, timeout=60, env_extra=None):
    env = dict(os.environ)
    if env_extra:
        env.update(env_extra)
    p = subprocess.run([str(a) for a in argv], cwd=str(cwd) if cwd else None,
                       capture_output=True, text=True, timeout=timeout, env=env)
    return p.returncode, p.stdout, p.stderr


def git_repo_cmd(repo, args, timeout=30):
    return run_simple(["git", "-C", str(repo)] + list(GIT_IDENTITY) + list(args), timeout=timeout)


def is_own_git_root(repo):
    """True only when <repo> has its own .git and is the top-level work tree (never walks up)."""
    repo = Path(repo)
    if not (repo / ".git").exists():
        return False
    rc, out, _ = git_repo_cmd(repo, ["rev-parse", "--show-toplevel"])
    if rc != 0 or not out.strip():
        return False
    try:
        return os.path.realpath(out.strip()) == os.path.realpath(str(repo))
    except OSError:
        return False


def bundle_ledger(ledger_dir, out_bundle):
    """Archive ledger history into a verified git bundle; never touch parent repos."""
    ledger = Path(ledger_dir)
    out_bundle = Path(out_bundle)
    if not ledger.exists():
        return {"archived": False, "reason": "ledger directory absent"}
    if not is_own_git_root(ledger):
        return {"archived": False, "reason": "ledger has no own .git root (skipped to avoid parent repo traversal)"}
    git_repo_cmd(ledger, ["add", "-A", "--", "."])
    rc_diff, _o, _e = git_repo_cmd(ledger, ["diff", "--cached", "--quiet", "HEAD"])
    if rc_diff != 0:
        git_repo_cmd(ledger, ["commit", "-q", "-m", "bench: final ledger snapshot"])
    rc, _o, err = git_repo_cmd(ledger, ["bundle", "create", str(out_bundle), "--all"], timeout=60)
    if rc != 0 or not out_bundle.is_file():
        return {"archived": False, "reason": f"git bundle create failed: {err[:200]}"}
    rc_v, out_v, err_v = run_simple(["git", "-C", str(ledger), "bundle", "verify", str(out_bundle)], timeout=30)
    rc_h, heads, _ = git_repo_cmd(ledger, ["rev-parse", "HEAD"])
    _, branches, _ = git_repo_cmd(ledger, ["bundle", "list-heads", str(out_bundle)])
    return {
        "archived": rc_v == 0,
        "verified": rc_v == 0,
        "path": out_bundle.name,
        "sha256": sha256_file(out_bundle) if out_bundle.is_file() else "",
        "size_bytes": out_bundle.stat().st_size if out_bundle.is_file() else 0,
        "head_sha": heads.strip() if rc_h == 0 else "",
        "heads": [l for l in branches.splitlines() if l.strip()],
        "verify_stderr": err_v.strip() if rc_v != 0 else "",
        "verify_stdout": out_v.strip()[:300] if rc_v == 0 else "",
    }


def load_task_meta(task_dir):
    return read_json(Path(task_dir) / "meta.json", None)


def list_v2_tasks(task_root=None):
    root = Path(task_root) if task_root else BENCH_ROOT / "v2_tasks"
    out = []
    if root.is_dir():
        for d in sorted(root.iterdir()):
            if d.is_dir() and (d / "meta.json").is_file():
                meta = load_task_meta(d)
                if meta and meta.get("suite") == "v2":
                    out.append(d.name)
    return sorted(out)
