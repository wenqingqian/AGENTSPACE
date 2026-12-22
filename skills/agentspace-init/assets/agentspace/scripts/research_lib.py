#!/usr/bin/env python3
"""Budget envelope, research-plan ownership, run-trial and statistics core (stdlib only).

Hard invariants enforced here (never delegated to prompt rules or host hooks):
- A child plan whose Parent column in plan/index.md is not `-` belongs exclusively
  to that research-plan: lifecycle verbs need the owning envelope's owner_token
  while running, or an explicit --manual-takeover once the envelope is stopped.
- Budget envelope ceilings stop all autonomous work. Invalid and tampered runs
  still consume trial budget; wall clock spans child dev-plans and child exp-plans.
- Machine failure triggers immediate report and stop: host self-repair is forbidden
  (no reboot/shutdown/remount/daemon restart commands ever run). Container restart
  is attempted only when container_mode and allow_container_restart are both true,
  a container marker is detected, and an explicit safe argv is configured.

Exposed through `scripts/as.py` verbs (as.py injects lock/commit hooks via setup()).
"""

import contextlib
import io
import datetime
import hashlib
import hmac
import json
import math
import os
from pathlib import Path
import re
import secrets
import shlex
import shutil
import signal
import statistics
import subprocess
import sys
import time

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import plan_index

AS_ROOT = Path(os.path.realpath(__file__)).parent.parent

_LOCK_FACTORY = None
_COMMIT_FN = None

HOST_REPAIR_TOKENS = (
    "reboot", "shutdown", "poweroff", "halt", "systemctl", "launchctl",
    "remount", "sysctl", "kextload", "fastboot", "recoveryos",
)
HOST_REPAIR_PHRASES = (
    "nvidia-smi -r", "nvidia-smi --gpu-reset", "init 0", "init 6",
    "mount -o remount", "/sbin/reboot", "/sbin/shutdown",
)

T_CRIT_95 = {
    1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571,
    6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262, 10: 2.228,
    11: 2.201, 12: 2.179, 13: 2.160, 14: 2.145, 15: 2.131,
    16: 2.120, 17: 2.110, 18: 2.101, 19: 2.093, 20: 2.086,
    21: 2.080, 22: 2.074, 23: 2.069, 24: 2.064, 25: 2.060,
    26: 2.056, 27: 2.052, 28: 2.048, 29: 2.045, 30: 2.042,
}


def setup(lock_factory=None, commit_fn=None):
    global _LOCK_FACTORY, _COMMIT_FN
    _LOCK_FACTORY = lock_factory
    _COMMIT_FN = commit_fn


def _lock():
    if _LOCK_FACTORY is not None:
        return _LOCK_FACTORY()
    return contextlib.nullcontext()


def _commit(msg, paths, no_commit=False):
    if _COMMIT_FN is not None:
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            _COMMIT_FN(msg, paths, no_commit=no_commit)


class HardInterrupt(Exception):
    def __init__(self, code, detail):
        super().__init__(f"{code}: {detail}")
        self.code = code
        self.detail = detail


class OwnershipError(Exception):
    pass


class EnvelopeError(Exception):
    pass


def today():
    return datetime.date.today().isoformat()


def norm_id(value):
    return plan_index.norm_id(value)


def die(msg, code=1):
    sys.stderr.write(f"error: {msg}\n")
    raise SystemExit(code)


def canonical_json(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def compute_seal(env):
    body = {k: v for k, v in env.items() if k != "seal"}
    return hashlib.sha256(canonical_json(body).encode("utf-8")).hexdigest()


def envelope_path(pkg):
    return Path(pkg) / "content" / "config" / "envelope.json"


def load_envelope_raw(pkg):
    p = envelope_path(pkg)
    if not p.is_file():
        return None
    try:
        obj = json.loads(p.read_text(encoding="utf-8"))
    except Exception as exc:
        raise EnvelopeError(f"envelope.json is not valid JSON: {exc}")
    if not isinstance(obj, dict) or obj.get("schema") != "agentspace.envelope/v1":
        raise EnvelopeError("envelope.json has wrong schema")
    return obj


def load_envelope_checked(pkg):
    env = load_envelope_raw(pkg)
    if env is None:
        raise EnvelopeError(f"no envelope.json for {pkg} (run as.py envelope-init first)")
    if env.get("seal") != compute_seal(env):
        raise EnvelopeError("envelope.json seal mismatch (file edited outside envelope verbs) — review and run as.py envelope-resume to approve")
    return env


def save_envelope(pkg, env):
    env["seal"] = compute_seal(env)
    p = envelope_path(pkg)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_name(p.name + ".tmp")
    tmp.write_text(json.dumps(env, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(str(tmp), str(p))


def ensure_content_entry(pkg, rel_path, purpose, git_policy, writer="script", status="active"):
    ci = Path(pkg) / "content_index.md"
    if not ci.is_file():
        return False
    text = ci.read_text(encoding="utf-8")
    for ln in text.splitlines():
        if ln.startswith("|"):
            cells = plan_index.split_row(ln)
            if cells and cells[0] == rel_path:
                return False
    lines = text.splitlines()
    out = []
    inserted = False
    in_entries = False
    for line in lines:
        if line.rstrip() == "## Entries":
            in_entries = True
        elif line.startswith("## "):
            in_entries = False
        if in_entries and not inserted and plan_index.is_sep(line):
            out.append(line)
            out.append(plan_index.format_row([rel_path, purpose, f"plan:{plan_index.norm_id(Path(pkg).name.split('-')[0])}", writer, git_policy, status]))
            inserted = True
            continue
        out.append(line)
    if inserted:
        plan_index.atomic_write_text(ci, "\n".join(out) + ("\n" if text.endswith("\n") else ""))
        return True
    return False


def rel_in_ledger(path):
    return Path(path).resolve().relative_to(AS_ROOT.resolve()).as_posix()


def append_progress_log(pkg, line):
    prog = Path(pkg) / "progress.md"
    if not prog.is_file():
        return
    text = prog.read_text(encoding="utf-8")
    lines = text.splitlines()
    h = None
    for i, l in enumerate(lines):
        if l.rstrip() == "## Log":
            h = i
            break
    if h is None:
        return
    end = len(lines)
    for j in range(h + 1, len(lines)):
        if lines[j].startswith("## "):
            end = j
            break
    body = [l for l in lines[h + 1:end] if l.strip()]
    body.append(f"- {today()} {line}")
    new_lines = lines[:h + 1] + [""] + body + [""] + lines[end:]
    plan_index.atomic_write_text(prog, "\n".join(new_lines) + "\n")


def elapsed_wall_s(env, now=None):
    now = time.time() if now is None else now
    end = env.get("stopped_epoch") if env.get("status", "").startswith("stopped:") and env.get("stopped_epoch") else now
    return max(0.0, float(end) - float(env.get("started_epoch", now)))


def dir_size_bytes(path):
    total = 0
    if not Path(path).is_dir():
        return 0
    for root, dirs, files in os.walk(path):
        for f in files:
            fp = Path(root) / f
            try:
                total += fp.stat().st_size
            except OSError:
                pass
    return total


def is_container_env():
    if any(Path(p).exists() for p in ("/.dockerenv", "/run/.containerenv")):
        return True
    return bool(os.environ.get("KUBERNETES_SERVICE_HOST") or os.environ.get("container"))


def assert_no_host_repair(argv):
    joined = " ".join(str(a) for a in argv).lower()
    for tok in HOST_REPAIR_TOKENS:
        if re.search(r"(^|[\s/;|])" + re.escape(tok) + r"([\s;|]|$)", joined):
            raise ValueError(f"command contains forbidden host-repair token: {tok}")
    for ph in HOST_REPAIR_PHRASES:
        if ph in joined:
            raise ValueError(f"command contains forbidden host-repair phrase: {ph}")


def handle_machine_failure(as_root, env, detail, pkg):
    print(f"HARD INTERRUPT machine_unhealthy: {detail}", file=sys.stderr)
    print("MACHINE POLICY: report only; host self-repair is forbidden (no reboot, shutdown, remount or host service restart).", file=sys.stderr)
    if env.get("container_mode") and env.get("allow_container_restart"):
        if not is_container_env():
            print("container restart allowed by policy but skipped: container marker not detected (refusing to touch host).", file=sys.stderr)
            return
        argv = [str(x) for x in (env.get("container_restart_command") or [])]
        if not argv:
            print("container restart allowed by policy: configure container_restart_command to run an explicit container restart command, or restart the container from its orchestrator.", file=sys.stderr)
            return
        try:
            assert_no_host_repair(argv)
        except ValueError as exc:
            print(f"container restart command rejected by safety policy: {exc}", file=sys.stderr)
            return
        print(f"attempting configured container restart (container_mode=true): {argv}", file=sys.stderr)
        try:
            p = subprocess.run(argv, shell=False, capture_output=True, text=True, timeout=60)
            print(f"container restart command exit={p.returncode}: {p.stdout.strip()[:300]}", file=sys.stderr)
        except Exception as exc:
            print(f"container restart attempt failed: {exc} — reporting to user, no further action", file=sys.stderr)


def trigger_hard_stop(as_root, pkg, env, code, detail):
    env["status"] = f"stopped:{code}"
    env["stop_reason"] = detail
    env["stopped_epoch"] = time.time()
    save_envelope(pkg, env)
    append_progress_log(pkg, f"HARD INTERRUPT ({code}): {detail}")
    if code == "machine_unhealthy":
        handle_machine_failure(as_root, env, detail, pkg)
    raise HardInterrupt(code, detail)


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def probe_environment(as_root, env, pkg):
    runs_dir = Path(pkg) / "content" / "runs"
    try:
        runs_dir.mkdir(parents=True, exist_ok=True)
        probe_file = runs_dir / f".probe-{os.getpid()}.tmp"
        with open(probe_file, "wb") as fh:
            fh.write(b"agentspace-probe\n")
            fh.flush()
            os.fsync(fh.fileno())
        with open(probe_file, "rb") as fh:
            if not fh.read():
                return False, "probe file read back empty"
        os.unlink(str(probe_file))
    except OSError as exc:
        return False, f"filesystem write/read probe failed ({exc.errno}: {exc.strerror}) — possible disk full, read-only mount or IO fault"

    workdir = Path(env.get("workdir") or as_root.parent)
    if not workdir.is_dir():
        return False, f"workdir missing: {workdir}"
    if env.get("git_workdir"):
        try:
            p = subprocess.run(["git", "-C", str(workdir), "status", "--porcelain"], capture_output=True, text=True, timeout=10)
            if p.returncode != 0:
                return False, f"git status failed in workdir ({p.stderr.strip()[:160]}) — repository or filesystem error"
        except Exception as exc:
            return False, f"git probe exception: {exc}"

    for rel in (env.get("eval_surface") or {}):
        fp = workdir / rel
        try:
            if not fp.is_file():
                return False, f"eval_surface input missing: {rel}"
            with open(fp, "rb") as fh:
                fh.read(16)
        except OSError as exc:
            return False, f"eval_surface input unreadable ({rel}: {exc})"

    pcmd = env.get("probe_command") or []
    if pcmd:
        try:
            p = subprocess.run(list(pcmd), cwd=str(workdir), capture_output=True, text=True, timeout=10, shell=False)
            if p.returncode != 0:
                return False, f"probe_command exited {p.returncode}: {(p.stderr or p.stdout).strip()[:160]}"
        except Exception as exc:
            return False, f"probe_command failed: {exc}"
    return True, "ok"


def owning_envelope(as_root, pid):
    pid = norm_id(pid)
    pkg = plan_index.find_pkg(as_root, pid)
    if pkg is None:
        die(f"plan:{pid} package not found under plan/")
    env = load_envelope_raw(pkg)
    if env is not None:
        return pid, pkg, pkg, env
    par = plan_index.parent_of(as_root, pid)
    if par != "-":
        ppkg = plan_index.find_pkg(as_root, par)
        if ppkg is not None:
            penv = load_envelope_raw(ppkg)
            if penv is not None:
                return par, ppkg, pkg, penv
    return None, None, pkg, None


def check_plan_access(as_root, pid, by_research=None, owner_token=None, manual_takeover=False, op="manage"):
    pid = norm_id(pid)
    pkg = plan_index.find_pkg(as_root, pid)
    if pkg is None:
        raise OwnershipError(f"plan:{pid} package not found under plan/")
    par = plan_index.parent_of(as_root, pid)
    token_ok = False
    env = None
    env_pkg = None
    if par != "-":
        env_pkg = plan_index.find_pkg(as_root, par)
        env = load_envelope_raw(env_pkg) if env_pkg is not None else None
        if env is None:
            raise OwnershipError(f"plan:{pid} is a child of plan:{par} but its envelope.json is missing")
        if owner_token and hmac.compare_digest(str(owner_token), str(env.get("owner_token", ""))):
            token_ok = True
        if manual_takeover:
            if env.get("status") == "running":
                raise OwnershipError(f"plan:{pid} belongs to running research-plan plan:{par}; stop the envelope first (envelope-stop) before manual takeover")
            return pkg, par, env
        if not token_ok or (by_research and norm_id(by_research) != par):
            raise OwnershipError(
                f"plan:{pid} belongs to research-plan plan:{par} and can only be handled by that research-plan "
                "(pass --by-research <id> and --owner-token from the owning envelope, or envelope-release/stop before manual handling)"
            )
        if env.get("status") != "running":
            raise OwnershipError(f"parent envelope for plan:{pid} is {env.get('status')} — child lifecycle operations are blocked until envelope-resume (or --manual-takeover when intentionally stopped)")
        return pkg, par, env

    kind = plan_index.plan_kind(pkg)
    own_env = load_envelope_raw(pkg) if (kind == "research-plan" or envelope_path(pkg).exists()) else None
    if own_env is not None and op in ("complete-plan", "revise-plan", "new-iteration", "close-iteration"):
        if own_env.get("status") == "running":
            if owner_token and hmac.compare_digest(str(owner_token), str(own_env.get("owner_token", ""))):
                return pkg, None, own_env
            raise OwnershipError(
                f"plan:{pid} has a running envelope — lifecycle changes must go through its owning loop (or stop with envelope-stop first)"
            )
        if manual_takeover:
            return pkg, None, own_env
    return pkg, None, own_env


def parse_owner_flags(args):
    rest = []
    by_research = None
    owner_token = os.environ.get("AS_RESEARCH_TOKEN", "")
    manual_takeover = False
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--by-research", "--owner-token"):
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            if a == "--by-research":
                by_research = args[i + 1]
            else:
                owner_token = args[i + 1]
            i += 2
            continue
        if a == "--manual-takeover":
            manual_takeover = True
            i += 1
            continue
        rest.append(a)
        i += 1
    return rest, by_research, owner_token, manual_takeover


def verify_research_parent_for_child(as_root, parent_id, by_research=None, owner_token=None):
    parent_id = norm_id(parent_id)
    ppkg = plan_index.find_pkg(as_root, parent_id)
    if ppkg is None:
        die(f"parent plan:{parent_id} not found under plan/")
    if plan_index.plan_kind(ppkg) != "research-plan":
        die(f"parent plan:{parent_id} is {plan_index.plan_kind(ppkg)}; children can only be nested under a research-plan")
    if plan_index.progress_status(ppkg) != "active":
        die(f"parent research-plan:{parent_id} is not active")
    try:
        env = load_envelope_checked(ppkg)
    except EnvelopeError as exc:
        die(str(exc))
    if env.get("status") != "running":
        die(f"parent envelope is {env.get('status')} — new children cannot be created")
    tok = owner_token or os.environ.get("AS_RESEARCH_TOKEN", "")
    if by_research and norm_id(by_research) != parent_id:
        die(f"--by-research {by_research} does not match parent {parent_id}")
    if not tok or not hmac.compare_digest(str(tok), str(env.get("owner_token", ""))):
        die(f"creating a child of research-plan:{parent_id} requires its --owner-token (exclusive ownership)")
    return ppkg, env


def parse_kv_options(args, value_flags, bool_flags):
    opts = {}
    pos = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in value_flags:
            if i + 1 >= len(args):
                die(f"{a} needs a value")
            opts.setdefault(a[2:], []).append(args[i + 1])
            i += 2
        elif a in bool_flags:
            opts[a[2:]] = True
            i += 1
        elif a.startswith("--"):
            die(f"unknown option: {a}")
        else:
            pos.append(a)
            i += 1
    return pos, opts


def _opt_int(opts, name, default, minimum=1):
    if name not in opts:
        return default
    raw = opts[name][-1]
    if not re.fullmatch(r"-?\d+", raw) or int(raw) < minimum:
        die(f"--{name} must be an integer >= {minimum}")
    return int(raw)


def _opt_float(opts, name, default, minimum=0.0):
    if name not in opts:
        return default
    try:
        v = float(opts[name][-1])
    except ValueError:
        die(f"--{name} must be a number")
    if not math.isfinite(v) or v < minimum:
        die(f"--{name} must be a finite number >= {minimum}")
    return v


def _split_csv(values):
    out = []
    for chunk in values or []:
        for item in str(chunk).split(","):
            item = item.strip()
            if item and item not in out:
                out.append(item)
    return out


def git_head_in(workdir):
    try:
        p = subprocess.run(["git", "-C", str(workdir), "rev-parse", "HEAD"], capture_output=True, text=True, timeout=5)
        return p.stdout.strip() if p.returncode == 0 else None
    except Exception:
        return None


def git_root_in(workdir):
    try:
        p = subprocess.run(["git", "-C", str(workdir), "rev-parse", "--show-toplevel"], capture_output=True, text=True, timeout=5)
        return p.stdout.strip() if p.returncode == 0 else None
    except Exception:
        return None


def default_workdir(as_root):
    root = git_root_in(as_root.parent)
    return root or str(as_root.parent)


def verb_envelope_init(args):
    pos, opts = parse_kv_options(
        args,
        ("--max-trials", "--max-wall-s", "--max-disk-mb", "--max-child-plans", "--per-trial-timeout-s",
         "--max-debug", "--min-seeds", "--min-delta", "--allowed-path", "--eval-surface", "--workdir",
         "--eval-command", "--primary-metric", "--direction", "--metric-pattern", "--metric-json-key",
         "--container-restart-command", "--probe-command", "--spec-file", "--max-holdout-evals"),
        ("--container-mode", "--allow-container-restart", "--commit-trials", "--no-commit", "--json"),
    )
    if len(pos) != 1:
        die("Usage: envelope-init <research-or-exp-id> [--max-trials N] [--eval-surface a.py,b.py] [--allowed-path train.py] ...")
    pid = norm_id(pos[0])
    as_root = AS_ROOT
    pkg = plan_index.find_pkg(as_root, pid)
    if pkg is None:
        die(f"plan:{pid} package not found under plan/")
    kind = plan_index.plan_kind(pkg)
    if kind not in ("research-plan", "exp-plan"):
        die(f"envelope-init supports research-plan or exp-plan packages (got {kind})")
    spec = {}
    if "spec-file" in opts:
        sf = Path(opts["spec-file"][-1])
        if not sf.is_file():
            die(f"--spec-file not found: {sf}")
        spec = json.loads(sf.read_text(encoding="utf-8"))
    workdir = Path(opts.get("workdir", [spec.get("workdir") or default_workdir(as_root)])[-1]).resolve()
    if not workdir.is_dir():
        die(f"--workdir does not exist: {workdir}")
    existing = envelope_path(pkg)
    if existing.exists():
        env = load_envelope_checked(pkg)
        print(json.dumps({"plan_id": pid, "already": True, "status": env["status"], "owner_token": env["owner_token"], "envelope": str(envelope_path(pkg))}, ensure_ascii=False) if opts.get("json") else f"envelope already initialized for plan:{pid} (status {env['status']}); owner_token={env['owner_token']}")
        return

    max_trials = _opt_int(opts, "max-trials", int(spec.get("max_trials", 50)))
    max_wall = _opt_int(opts, "max-wall-s", int(spec.get("max_wall_clock_s", 3600)))
    max_disk = _opt_int(opts, "max-disk-mb", int(spec.get("max_disk_mb", 2048)))
    max_children = _opt_int(opts, "max-child-plans", int(spec.get("max_child_plans", 20)), minimum=0)
    per_timeout = _opt_int(opts, "per-trial-timeout-s", int(spec.get("per_trial_timeout_s", 300)))
    max_debug = _opt_int(opts, "max-debug", int(spec.get("max_debug_attempts", 2)), minimum=0)
    min_seeds = _opt_int(opts, "min-seeds", int(spec.get("min_seeds", 3)))
    min_delta = _opt_float(opts, "min-delta", float(spec.get("min_delta", 0.0)))
    max_holdout = _opt_int(opts, "max-holdout-evals", int(spec.get("max_holdout_evals", 3))) if "max-holdout-evals" in opts else int(spec.get("max_holdout_evals", 3))

    allowed = _split_csv(opts.get("allowed-path")) or [str(x) for x in spec.get("allowed_edit_paths", [])]
    allowed = [p.replace("\\", "/").strip("/") for p in allowed if p and ".." not in Path(p).parts and not Path(p).is_absolute()]
    es_input = opts.get("eval-surface") or spec.get("eval_surface") or []
    es_paths = sorted(es_input) if isinstance(es_input, dict) else _split_csv(es_input if isinstance(es_input, list) else [es_input])
    eval_surface = {}
    for rel in es_paths:
        rel = str(rel).replace("\\", "/").strip()
        fp = workdir / rel
        if not fp.is_file():
            die(f"eval_surface file not found under workdir: {rel}")
        eval_surface[rel] = sha256_file(fp)

    direction = (opts.get("direction", [spec.get("direction", "higher")])[-1]).strip()
    if direction not in ("higher", "lower"):
        die("--direction must be higher or lower")
    eval_cmd_raw = opts.get("eval-command", [spec.get("eval_command", "")])[-1]
    if isinstance(eval_cmd_raw, list):
        eval_argv = [str(x) for x in eval_cmd_raw]
    else:
        eval_argv = shlex.split(str(eval_cmd_raw)) if str(eval_cmd_raw).strip() else []

    container_restart_raw = opts.get("container-restart-command", [spec.get("container_restart_command", "")])[-1]
    if isinstance(container_restart_raw, list):
        container_restart_argv = [str(x) for x in container_restart_raw]
    else:
        container_restart_argv = shlex.split(str(container_restart_raw)) if str(container_restart_raw).strip() else []
    if container_restart_argv:
        try:
            assert_no_host_repair(container_restart_argv)
        except ValueError as exc:
            die(str(exc))

    probe_raw = opts.get("probe-command", [spec.get("probe_command", "")])[-1]
    probe_argv = list(probe_raw) if isinstance(probe_raw, list) else (shlex.split(str(probe_raw)) if str(probe_raw).strip() else [])

    env = {
        "schema": "agentspace.envelope/v1",
        "plan": pid,
        "status": "running",
        "stop_reason": "",
        "created": today(),
        "started_epoch": time.time(),
        "stopped_epoch": None,
        "owner_token": secrets.token_hex(16),
        "revision": 1,
        "limits": {
            "max_trials": max_trials,
            "max_wall_clock_s": max_wall,
            "max_disk_mb": max_disk,
            "max_child_plans": max_children,
            "per_trial_timeout_s": per_timeout,
            "max_debug_attempts": max_debug,
            "min_seeds": min_seeds,
            "min_delta": min_delta,
            "max_holdout_evals": max_holdout,
        },
        "allowed_edit_paths": allowed,
        "workdir": str(workdir),
        "git_workdir": bool(git_root_in(workdir)),
        "eval_surface": eval_surface,
        "primary_metric": opts.get("primary-metric", [spec.get("primary_metric", "score")])[-1],
        "direction": direction,
        "metric_pattern": opts.get("metric-pattern", [spec.get("metric_pattern", "")])[-1],
        "metric_json_key": opts.get("metric-json-key", [spec.get("metric_json_key", "")])[-1],
        "eval_command": eval_argv,
        "commit_trials": bool(opts.get("commit-trials") or spec.get("commit_trials", False)),
        "revert_on_discard": bool(spec.get("revert_on_discard", True)),
        "container_mode": bool(opts.get("container-mode") or spec.get("container_mode", False)),
        "allow_container_restart": bool(opts.get("allow-container-restart") or spec.get("allow_container_restart", False)),
        "container_restart_command": container_restart_argv,
        "probe_command": probe_argv,
        "usage": {"trials_used": 0, "holdout_used": 0},
    }
    with _lock():
        save_envelope(pkg, env)
        ensure_content_entry(pkg, "content/config/envelope.json", "Autonomy budget envelope (script-managed seal)", "tracked", writer="script", status="active")
        ensure_content_entry(pkg, "content/runs/", "Raw trial logs, per-trial configs and STOP markers", "local", writer="script", status="active")
        plan_index.rebuild_plan_view(as_root)
    out = {
        "plan_id": pid,
        "status": env["status"],
        "owner_token": env["owner_token"],
        "limits": env["limits"],
        "envelope": rel_in_ledger(envelope_path(pkg)),
    }
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else
          f"envelope initialized for plan:{pid}: status=running, max_trials={max_trials}, max_wall_clock_s={max_wall}, owner_token={env['owner_token']}")
    _commit(f"envelope: init {pid}", [rel_in_ledger(envelope_path(pkg)), rel_in_ledger(pkg / "content_index.md"), "plan.md", rel_in_ledger(pkg / "progress.md")], no_commit=bool(opts.get("no-commit")))


def tree_pkgs(as_root, root_id):
    _, rows, _ = plan_index.read_index(as_root)
    root_id = norm_id(root_id)
    out = []
    rpkg = plan_index.find_pkg(as_root, root_id)
    if rpkg is not None:
        out.append((root_id, rpkg))
    for pid, r in sorted(rows.items()):
        if (r.get("Parent") or "-") == root_id and pid != root_id:
            cpkg = plan_index.find_pkg(as_root, pid)
            if cpkg is not None:
                out.append((pid, cpkg))
    return out


def tree_disk_bytes(as_root, root_id):
    seen = set()
    total = 0
    for _pid, pkg in tree_pkgs(as_root, root_id):
        rp = (pkg / "content" / "runs").resolve()
        if str(rp) in seen:
            continue
        seen.add(str(rp))
        total += dir_size_bytes(rp)
    return total


def check_envelope_budget(as_root, env_pkg, env, need_child_slot=False):
    if env.get("status") != "running":
        raise HardInterrupt(env.get("status", "stopped:unknown").split(":", 1)[1] if ":" in env.get("status", "") else "stopped", env.get("stop_reason", "envelope not running"))
    lim = env["limits"]
    used = env.get("usage", {}).get("trials_used", 0)
    if used >= lim["max_trials"]:
        trigger_hard_stop(as_root, env_pkg, env, "budget_trials", f"trials_used {used} >= max_trials {lim['max_trials']}")
    wall = elapsed_wall_s(env)
    if wall >= lim["max_wall_clock_s"]:
        trigger_hard_stop(as_root, env_pkg, env, "budget_wall_clock", f"elapsed wall clock {wall:.1f}s >= max_wall_clock_s {lim['max_wall_clock_s']}s (includes child dev-plans)")
    disk_b = tree_disk_bytes(as_root, env["plan"])
    max_disk_b = lim["max_disk_mb"] * 1024 * 1024
    if disk_b > max_disk_b:
        trigger_hard_stop(as_root, env_pkg, env, "budget_disk", f"trial artifacts {disk_b} bytes exceed max_disk_mb {lim['max_disk_mb']}")
    if need_child_slot:
        _, rows, _ = plan_index.read_index(as_root)
        n_children = sum(1 for r in rows.values() if (r.get("Parent") or "-") == norm_id(env["plan"]))
        if n_children >= lim["max_child_plans"]:
            trigger_hard_stop(as_root, env_pkg, env, "budget_child_plans", f"child plan count {n_children} >= max_child_plans {lim['max_child_plans']}")


def check_stop_file(env_pkg):
    return (Path(env_pkg) / "content" / "runs" / "STOP").is_file()


def verb_envelope_status(args):
    pos, opts = parse_kv_options(args, (), ("--json",))
    if len(pos) != 1:
        die("Usage: envelope-status <plan-id> [--json]")
    pid = norm_id(pos[0])
    env_id, env_pkg, exp_pkg, env_raw = owning_envelope(AS_ROOT, pid)
    if env_raw is None:
        die(f"plan:{pid} has no budget envelope")
    try:
        env = load_envelope_checked(env_pkg)
        seal_ok = True
    except EnvelopeError as exc:
        env = env_raw
        seal_ok = False
    lim = env["limits"]
    usage = env["usage"]
    wall = elapsed_wall_s(env)
    out = {
        "plan_id": pid,
        "envelope_plan": env["plan"],
        "status": env["status"],
        "stop_reason": env.get("stop_reason", ""),
        "seal_ok": seal_ok,
        "stop_file_present": check_stop_file(env_pkg),
        "trials_used": usage.get("trials_used", 0),
        "max_trials": lim["max_trials"],
        "remaining_trials": max(0, lim["max_trials"] - usage.get("trials_used", 0)),
        "wall_clock_used_s": round(wall, 1),
        "max_wall_clock_s": lim["max_wall_clock_s"],
        "remaining_wall_clock_s": round(max(0.0, lim["max_wall_clock_s"] - wall), 1),
        "disk_used_mb": round(tree_disk_bytes(AS_ROOT, env["plan"]) / (1024 * 1024), 3),
        "max_disk_mb": lim["max_disk_mb"],
        "revision": env.get("revision", 1),
    }
    if opts.get("json"):
        print(json.dumps(out, ensure_ascii=False))
    else:
        print(f"envelope plan:{env['plan']} status={env['status']} seal_ok={seal_ok} trials={out['trials_used']}/{out['max_trials']} wall={out['wall_clock_used_s']}/{out['max_wall_clock_s']}s disk={out['disk_used_mb']}/{out['max_disk_mb']}MB")
        if env.get("stop_reason"):
            print(f"stop_reason: {env['stop_reason']}")


def verb_envelope_check(args):
    pos, opts = parse_kv_options(args, (), ("--json", "--no-commit"))
    if len(pos) != 1:
        die("Usage: envelope-check <plan-id> [--json]")
    env_id, env_pkg, _exp, _raw = owning_envelope(AS_ROOT, norm_id(pos[0]))
    if env_pkg is None:
        die(f"plan:{pos[0]} has no budget envelope")
    with _lock():
        try:
            env = load_envelope_checked(env_pkg)
        except EnvelopeError as exc:
            die(str(exc))
        if check_stop_file(env_pkg):
            trigger_hard_stop(AS_ROOT, env_pkg, env, "user_stop", "STOP marker present in content/runs/STOP")
        check_envelope_budget(AS_ROOT, env_pkg, env)
        ok_probe, detail = probe_environment(AS_ROOT, env, env_pkg)
        if not ok_probe:
            trigger_hard_stop(AS_ROOT, env_pkg, env, "machine_unhealthy", detail)
        plan_index.rebuild_plan_view(AS_ROOT)
    print(json.dumps({"ok": True, "plan_id": env_id, "status": "running"}, ensure_ascii=False) if opts.get("json") else f"envelope ok (plan:{env_id}, status=running)")


def verb_envelope_stop(args):
    pos, opts = parse_kv_options(args, ("--reason", "--code"), ("--no-commit", "--json"))
    if len(pos) != 1:
        die("Usage: envelope-stop <plan-id> [--reason text] [--no-commit]")
    env_id, env_pkg, _exp, _raw = owning_envelope(AS_ROOT, norm_id(pos[0]))
    if env_pkg is None:
        die(f"plan:{pos[0]} has no budget envelope")
    reason = opts.get("reason", ["manual stop requested"]) [-1]
    code = opts.get("code", ["user_stop"])[-1]
    with _lock():
        env = load_envelope_raw(env_pkg)
        if not env["status"].startswith("stopped:"):
            env["status"] = f"stopped:{code}"
            env["stop_reason"] = reason
            env["stopped_epoch"] = time.time()
            save_envelope(env_pkg, env)
            append_progress_log(env_pkg, f"envelope stopped ({code}): {reason}")
        plan_index.rebuild_plan_view(AS_ROOT)
    out = {"plan_id": env_id, "status": env["status"], "stop_reason": env.get("stop_reason", "")}
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else f"envelope plan:{env_id} {env['status']}: {env.get('stop_reason', '')}")
    _commit(f"envelope: stop {env_id}", [rel_in_ledger(envelope_path(env_pkg)), rel_in_ledger(env_pkg / "progress.md"), "plan.md"], no_commit=bool(opts.get("no-commit")))


def verb_envelope_resume(args):
    pos, opts = parse_kv_options(
        args,
        ("--reason", "--max-trials", "--max-wall-s", "--max-child-plans", "--min-seeds", "--min-delta"),
        ("--no-commit", "--json"),
    )
    if len(pos) != 1:
        die("Usage: envelope-resume <plan-id> [--max-trials N] [--max-wall-s S] [--reason text]")
    pid = norm_id(pos[0])
    pkg = plan_index.find_pkg(AS_ROOT, pid)
    if pkg is None or not envelope_path(pkg).is_file():
        die(f"plan:{pid} has no envelope.json at its own package")
    if plan_index.progress_status(pkg) != "active":
        die(f"plan:{pid} must be active to resume its envelope")
    with _lock():
        env = load_envelope_raw(pkg)
        seal_broken = env.get("seal") != compute_seal(env)
        if not env["status"].startswith("stopped:") and not seal_broken:
            print(f"envelope plan:{pid} is already running")
            return
        lim = env["limits"]
        for flag, key in (("--max-trials", "max_trials"), ("--max-wall-s", "max_wall_clock_s"), ("--max-child-plans", "max_child_plans"), ("--min-seeds", "min_seeds")):
            if flag[2:] in opts:
                v = opts[flag[2:]][-1]
                if not v.isdigit() or int(v) < (0 if key == "max_child_plans" else 1):
                    die(f"{flag} must be a non-negative integer")
                lim[key] = int(v)
        if "min-delta" in opts:
            lim["min_delta"] = float(opts["min-delta"][-1])
        env["status"] = "running"
        env["stop_reason"] = ""
        env["stopped_epoch"] = None
        env["revision"] = int(env.get("revision", 1)) + 1
        save_envelope(pkg, env)
        append_progress_log(pkg, f"envelope resumed (revision {env['revision']}): {opts.get('reason', ['user approved resume'])[-1]}")
        plan_index.rebuild_plan_view(AS_ROOT)
    print(f"envelope plan:{pid} resumed to running (revision {env['revision']})")
    _commit(f"envelope: resume {pid}", [rel_in_ledger(envelope_path(pkg)), rel_in_ledger(pkg / "progress.md"), "plan.md"], no_commit=bool(opts.get("no-commit")))


def replace_h2_body(text, heading, body_text):
    lines = text.splitlines()
    h = None
    for i, l in enumerate(lines):
        if l.rstrip() == f"## {heading}":
            h = i
            break
    if h is None:
        raise ValueError(f"heading ## {heading} not found")
    end = len(lines)
    for j in range(h + 1, len(lines)):
        if lines[j].startswith("## "):
            end = j
            break
    return "\n".join(lines[:h + 1] + ["", body_text.rstrip(), ""] + lines[end:]) + "\n"


def _fill_child_documents(as_root, pkg, pid, parent_id, kind, opts):
    schema = json.loads((as_root / "templates" / "plan-schema.json").read_text(encoding="utf-8"))
    title = opts.get("title", ["child experiment"])[0]
    goal = opts.get("goal", ["advance the parent research goal"])[0]
    context = opts.get("context", [f"Child {kind} of research-plan plan:{parent_id} running inside its budget envelope."])[0]
    accept = opts.get("accept", [goal])[0]
    env = load_envelope_raw(plan_index.find_pkg(as_root, parent_id))
    lim = env["limits"]
    allowed = ", ".join(env.get("allowed_edit_paths") or []) or "(only explicit experiment config paths)"
    es = ", ".join(sorted((env.get("eval_surface") or {}).keys())) or "(none registered)"

    h2_body = {
        "Goal": goal,
        "Context": context,
        "Scope": f"### In scope\n\n- {goal}\n\n### Out of scope\n\n- Modifying eval_surface files, exceeding envelope budgets, pushing git remotes or touching files outside the research envelope.",
        "Constraints": (
            f"- Owned exclusively by research-plan plan:{parent_id}; external lifecycle operations are forbidden.\n"
            f"- Allowed edit paths inside envelope: {allowed}.\n"
            f"- Locked eval_surface files: {es}.\n"
            f"- Parent budget limits: max_trials={lim['max_trials']}, max_wall_clock_s={lim['max_wall_clock_s']}, max_child_plans={lim['max_child_plans']}."
        ),
        "Change surface": f"- {allowed} (within research-plan {parent_id} branch/worktree).",
        "Approach": opts.get("approach", ["Make minimal verifiable changes toward the child goal, commit cleanly through commit-check.sh, and record results."])[0],
        "Question": opts.get("question", [goal])[0],
        "Hypotheses": (
            "| ID | Hypothesis | Falsification |\n"
            "| --- | --- | --- |\n"
            f"| H1 | {opts.get('hypothesis', [goal])[0]} | {opts.get('falsification', ['Primary metric fails Decision rules across required seeds'])[0]} |"
        ),
        "Experiment design": (
            f"- Primary metric: {env['primary_metric']} (direction {env['direction']}).\n"
            f"- Seeds pinned by loop via run-trial --seed; baseline and candidates run under identical eval_surface and budget.\n"
            f"- Decisions use paired confidence intervals (min_seeds={lim['min_seeds']}, min_delta={lim['min_delta']})."
        ),
        "Decision rules": (
            "| Outcome | Criterion | Action |\n"
            "| --- | --- | --- |\n"
            f"| adopt | Paired improvement CI lower bound exceeds min_delta={lim['min_delta']} across >= {lim['min_seeds']} seeds | Recommend adoption to research-plan and keep code |\n"
            "| reject | Improvement confidence interval is below the decision threshold or direction worsens | Roll back code and record lesson |\n"
            "| inconclusive | Insufficient seeds or confidence interval overlaps decision threshold | Gather more seeds within remaining budget or switch branch |"
        ),
        "Budget and stop conditions": (
            f"- Inherits parent envelope hard caps (trials, wall clock, child plans, disk).\n"
            f"- Per-trial timeout: {lim['per_trial_timeout_s']}s; max debug attempts per broken direction: {lim['max_debug_attempts']}.\n"
            "- Hard interrupts (budget exhausted, machine failure, unrecoverable eval_surface, permission boundary, STOP/contract mismatch) stop the parent envelope immediately."
        ),
        "Acceptance criteria": f"| ID | Criterion | Verification |\n| --- | --- | --- |\n| AC-1 | {accept} | Automated trial evidence in runs.jsonl and check-decision / test check |",
        "References": f"- Parent research-plan plan:{parent_id}\n- Envelope: content/config/envelope.json",
    }
    lines = [
        "---",
        "schema: agentspace.plan/v2",
        f"kind: {kind}",
        f"id: {pid}",
        f"created: {today()}",
        "---",
        "",
        f"# plan:{pid} — {title}",
        "",
    ]
    for sec in schema["kinds"][kind]["plan_sections"]:
        lines.append(f"## {sec}")
        lines.append("")
        lines.append(h2_body[sec])
        lines.append("")
    plan_index.atomic_write_text(Path(pkg) / "plan.md", "\n".join(lines).rstrip("\n") + "\n")

    prog_path = Path(pkg) / "progress.md"
    ptext = prog_path.read_text(encoding="utf-8")
    ptext = replace_h2_body(ptext, "Current state", f"- Child {kind} started by research-plan plan:{parent_id} inside its budget envelope.\n- Next: execute child tasks/rounds and close with evidence.")
    if kind == "dev-plan":
        ptext = replace_h2_body(ptext, "Tasks", f"- [ ] T01 [AC-1] {goal}")
    plan_index.atomic_write_text(prog_path, ptext)


def verb_research_new_child(args):
    _rest_o, by_research, owner_token, _mt = parse_owner_flags(args)
    # re-parse from filtered flags cleanly
    clean_args = list(_rest_o)
    pos, opts = parse_kv_options(
        clean_args,
        ("--kind", "--title", "--goal", "--question", "--context", "--accept", "--approach", "--hypothesis", "--falsification"),
        ("--no-commit", "--json"),
    )
    if len(pos) != 1:
        die("Usage: as.py research-new-child <research-id> --kind dev|exp --title T --goal G [--owner-token T]")
    parent_id = norm_id(pos[0])
    token = opts.get("owner-token", [owner_token])[-1] if "owner-token" in opts else owner_token
    kind_short = opts.get("kind", [""])[-1]
    kind = {"dev": "dev-plan", "dev-plan": "dev-plan", "exp": "exp-plan", "exp-plan": "exp-plan"}.get(kind_short)
    if not kind:
        die("--kind must be dev or exp for a research child")
    title = opts.get("title", [""])[-1]
    if not title:
        die("--title is required (lowercase english words and digits separated by spaces)")
    opts["title"] = [title]
    as_root = AS_ROOT
    cid = None
    child_pkg = None
    with _lock():
        if not token:
            raw_e = load_envelope_raw(plan_index.find_pkg(as_root, parent_id) or Path("/nonexistent"))
            token = (raw_e or {}).get("owner_token", "")
        ppkg, env = verify_research_parent_for_child(as_root, parent_id, by_research=parent_id, owner_token=token)
        if check_stop_file(ppkg):
            trigger_hard_stop(as_root, ppkg, env, "user_stop", "STOP marker present")
        ok_probe, detail = probe_environment(as_root, env, ppkg)
        if not ok_probe:
            trigger_hard_stop(as_root, ppkg, env, "machine_unhealthy", detail)
        check_envelope_budget(as_root, ppkg, env, need_child_slot=True)

        env_sub = dict(os.environ, AS_LOCK_EXTERNAL="1", AS_RESEARCH_TOKEN=token)
        cmd = [
            "bash", str(as_root / "scripts" / "new-plan.sh"), title,
            "--kind", "dev" if kind == "dev-plan" else "exp",
            "--parent", parent_id,
            "--by-research", parent_id,
            "--owner-token", token,
            "--no-commit",
        ]
        p = subprocess.run(cmd, cwd=str(as_root.parent), capture_output=True, text=True, env=env_sub)
        m = re.search(r"plan:(\d+) created", p.stdout)
        if p.returncode != 0 or not m:
            sys.stderr.write(p.stdout + p.stderr)
            die(f"new-plan.sh failed inside research envelope: exit {p.returncode}")
        cid = m.group(1)
        child_pkg = plan_index.find_pkg(as_root, cid)
        try:
            _fill_child_documents(as_root, child_pkg, cid, parent_id, kind, opts)
            sp = subprocess.run(
                [sys.executable or "python3", str(as_root / "scripts" / "as.py"), "start-plan", cid,
                 "--by-research", parent_id, "--owner-token", token, "--no-commit", "--json"],
                cwd=str(as_root.parent), capture_output=True, text=True,
                env=dict(os.environ, AS_LOCK_EXTERNAL="1", AS_RESEARCH_TOKEN=token),
            )
            if sp.returncode != 0:
                raise RuntimeError(f"child start-plan failed:\n{sp.stdout}\n{sp.stderr}")
            plan_index.render_child_plans(as_root, parent_id)
            plan_index.rebuild_plan_view(as_root)
            append_progress_log(ppkg, f"child plan:{cid} ({kind}) created and started inside envelope")
        except Exception as exc:
            _, rows, order = plan_index.read_index(as_root)
            rows.pop(cid, None)
            order = [x for x in order if x != cid]
            if child_pkg is not None and child_pkg.is_dir():
                shutil.rmtree(str(child_pkg))
            plan_index.write_index(as_root, rows, order)
            plan_index.render_child_plans(as_root, parent_id)
            plan_index.rebuild_plan_view(as_root)
            die(f"research-new-child rolled back child plan:{cid}: {exc}")

    out = {"plan_id": cid, "kind": kind, "parent": parent_id, "status": "active", "path": child_pkg.relative_to(as_root).as_posix()}
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else f"child {kind} plan:{cid} started under plan:{parent_id} → {out['path']}")
    _commit(
        f"research: child {cid} of {parent_id}",
        ["plan.md", "plan/index.md", rel_in_ledger(ppkg / "progress.md"), child_pkg.relative_to(as_root).as_posix()],
        no_commit=bool(opts.get("no-commit")),
    )


def load_runs_file(path):
    out = []
    if not Path(path).is_file():
        return out
    for lineno, raw in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        if not raw.strip():
            continue
        obj = json.loads(raw)
        if isinstance(obj, dict) and obj.get("run_id"):
            out.append(obj)
    return out


def collect_tree_runs(as_root, env_root_id):
    runs = []
    for _pid, pkg in tree_pkgs(as_root, env_root_id):
        for r in load_runs_file(pkg / "runs.jsonl"):
            runs.append(r)
    return runs


def canonical_config(opts):
    if "config-json" in opts:
        raw = opts["config-json"][-1]
        obj = json.loads(raw, parse_constant=lambda x: (_ for _ in ()).throw(ValueError(x)))
        canon = canonical_json(obj)
        return canon, opts.get("label", [canon[:60]])[-1]
    if "config-file" in opts:
        fp = Path(opts["config-file"][-1])
        if not fp.is_file():
            die(f"--config-file not found: {fp}")
        text = fp.read_text(encoding="utf-8")
        try:
            obj = json.loads(text)
            canon = canonical_json(obj)
        except Exception:
            canon = text
        return canon, fp.name
    die("run-trial requires --config-json or --config-file")


def next_trial_ids(exp_pkg, runs):
    mx = 0
    used_ids = set()
    for r in runs:
        rid = str(r.get("run_id", ""))
        used_ids.add(rid)
        m = re.fullmatch(r"R(\d+)", rid)
        if m:
            mx = max(mx, int(m.group(1)))
    k = mx + 1
    while f"R{k}" in used_ids or (Path(exp_pkg) / "content" / "runs" / f"r{k}").exists():
        k += 1
    return f"R{k}", Path(exp_pkg) / "content" / "runs" / f"r{k}"


def extract_metric(log_text, run_dir, env):
    pm = env.get("primary_metric") or "score"
    jkey = env.get("metric_json_key") or ""
    if jkey:
        candidates = []
        mfile = Path(run_dir) / "metrics.json"
        if mfile.is_file():
            try:
                candidates.append(json.loads(mfile.read_text(encoding="utf-8")))
            except Exception:
                pass
        for line in reversed(log_text.splitlines()):
            s = line.strip()
            if s.startswith("{") and s.endswith("}"):
                try:
                    candidates.append(json.loads(s))
                except Exception:
                    pass
        for obj in candidates:
            cur = obj
            ok = True
            for part in jkey.split("."):
                if isinstance(cur, dict) and part in cur:
                    cur = cur[part]
                else:
                    ok = False
                    break
            if ok and isinstance(cur, (int, float)) and not isinstance(cur, bool) and math.isfinite(cur):
                return float(cur)
    pat = env.get("metric_pattern") or rf"{re.escape(pm)}\s*[:=]\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)"
    matches = re.findall(pat, log_text, flags=re.M)
    if matches:
        last = matches[-1]
        if isinstance(last, tuple):
            last = last[0]
        try:
            val = float(last)
            if math.isfinite(val):
                return val
        except (TypeError, ValueError):
            return None
    return None


def check_eval_surface(env):
    workdir = Path(env["workdir"])
    mismatches = []
    for rel, expected in (env.get("eval_surface") or {}).items():
        fp = workdir / rel
        cur = sha256_file(fp) if fp.is_file() else None
        if cur != expected:
            mismatches.append(rel)
    return sorted(mismatches)


def restore_eval_surface(env, rels):
    workdir = Path(env["workdir"])
    if not rels:
        return []
    if env.get("git_workdir"):
        subprocess.run(["git", "-C", str(workdir), "checkout", "--"] + list(rels), capture_output=True, text=True, timeout=20)
    return check_eval_surface(env)


def _is_allowed_path(rel, allowed):
    rel = rel.strip()
    for a in allowed:
        a = a.strip("/")
        if rel == a or rel.startswith(a + "/"):
            return True
    return False


def git_dirty_tracked(workdir):
    try:
        p = subprocess.run(["git", "-C", str(workdir), "status", "--porcelain", "--untracked-files=no"], capture_output=True, text=True, timeout=10)
        out = []
        for line in p.stdout.splitlines():
            if len(line) > 3:
                path = line[3:].strip()
                if " -> " in path:
                    path = path.split(" -> ")[-1].strip()
                out.append(path.strip('"'))
        return set(out)
    except Exception:
        return set()


def snapshot_allowed_files(workdir, allowed, run_dir):
    pre_dir = Path(run_dir) / "_pre"
    existing = {}
    for a in allowed:
        src = Path(workdir) / a
        dst = pre_dir / a
        if src.is_file():
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(str(src), str(dst))
            existing[a] = "file"
        elif src.is_dir():
            if dst.exists():
                shutil.rmtree(str(dst))
            shutil.copytree(str(src), str(dst))
            existing[a] = "dir"
        else:
            existing[a] = "absent"
    return existing


def rollback_allowed_files(workdir, allowed, pre_map, run_dir):
    pre_dir = Path(run_dir) / "_pre"
    for a, state in pre_map.items():
        dst = Path(workdir) / a
        src = pre_dir / a
        if state == "absent":
            if dst.is_file() or dst.is_symlink():
                dst.unlink()
            elif dst.is_dir():
                shutil.rmtree(str(dst))
        elif state == "file":
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(str(src), str(dst))
        elif state == "dir":
            if dst.exists():
                shutil.rmtree(str(dst))
            shutil.copytree(str(src), str(dst))


def verb_research_iterate(args):
    pos, _opts = parse_kv_options(args, (), ("--no-commit",))
    if len(pos) != 2:
        die("Usage: as.py research-iterate <child-plan-id> \"title\"")
    pid = norm_id(pos[0])
    title = pos[1]
    par = plan_index.parent_of(AS_ROOT, pid)
    if par == "-":
        die(f"plan:{pid} is not a child of a research-plan")
    env = load_envelope_checked(plan_index.find_pkg(AS_ROOT, par))
    cmd = ["bash", str(AS_ROOT / "scripts" / "new-iteration.sh"), pid, title, "--by-research", par, "--owner-token", env["owner_token"]]
    if "--no-commit" in args:
        cmd.append("--no-commit")
    r = subprocess.run(cmd, cwd=str(AS_ROOT.parent))
    return r.returncode


def verb_research_close_iteration(args):
    pos, _opts = parse_kv_options(args, (), ("--no-commit",))
    if len(pos) != 2:
        die("Usage: as.py research-close-iteration <iteration-id> \"result\"")
    rid = norm_id(pos[0])
    result = pos[1]
    iidx = AS_ROOT / "iterations" / "index.md"
    plan_ref = ""
    for line in iidx.read_text(encoding="utf-8").splitlines() if iidx.is_file() else []:
        cells = [c.strip() for c in line.replace("\\|", "\x1f").split("|")]
        if len(cells) > 3 and cells[1].isdigit() and int(cells[1]) == int(rid):
            plan_ref = cells[2].replace("\x1f", "|")
            break
    m = re.search(r"(\d+)", plan_ref)
    par = None
    if m:
        owner_plan = norm_id(m.group(1))
        p2 = plan_index.parent_of(AS_ROOT, owner_plan)
        par = p2 if p2 != "-" else (owner_plan if plan_index.plan_kind(plan_index.find_pkg(AS_ROOT, owner_plan) or Path("/nonexistent")) == "research-plan" else None)
    cmd = ["bash", str(AS_ROOT / "scripts" / "close-iteration.sh"), rid, result]
    if par:
        env = load_envelope_checked(plan_index.find_pkg(AS_ROOT, par))
        cmd += ["--by-research", par, "--owner-token", env["owner_token"]]
    if "--no-commit" in args:
        cmd.append("--no-commit")
    r = subprocess.run(cmd, cwd=str(AS_ROOT.parent))
    return r.returncode


def verb_research_complete_child(args):
    clean_args, _br, _tok, _mt = parse_owner_flags(args)
    pos, opts = parse_kv_options(clean_args, (), ("--no-commit", "--json"))
    if len(pos) != 3:
        die("Usage: as.py research-complete-child <child-id> <done|failed|abandoned> \"result\"")
    cid = norm_id(pos[0])
    par = plan_index.parent_of(AS_ROOT, cid)
    if par == "-":
        die(f"plan:{cid} is not a child of a research-plan (use complete-plan.sh for top-level plans)")
    env = load_envelope_checked(plan_index.find_pkg(AS_ROOT, par))
    cmd = ["bash", str(AS_ROOT / "scripts" / "complete-plan.sh"), cid, pos[1], pos[2], "--by-research", par, "--owner-token", env["owner_token"]]
    if "--no-commit" in args or opts.get("no-commit"):
        cmd.append("--no-commit")
    r = subprocess.run(cmd, cwd=str(AS_ROOT.parent), capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stdout + r.stderr)
        die(f"research-complete-child failed for plan:{cid} (child left open; finish its Tasks/Verification/report first)")
    out = {"plan_id": cid, "status": pos[1]}
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else r.stdout.strip())


def verb_research_close(args):
    clean_args, _br, _tok, _mt = parse_owner_flags(args)
    pos, opts = parse_kv_options(clean_args, (), ("--no-commit", "--json"))
    if len(pos) != 3:
        die("Usage: as.py research-close <research-id> <done|failed|abandoned> \"result\"")
    rid = norm_id(pos[0])
    rpkg = plan_index.find_pkg(AS_ROOT, rid)
    if rpkg is None or plan_index.plan_kind(rpkg) != "research-plan":
        die(f"plan:{rid} is not a research-plan package")
    env = load_envelope_checked(rpkg)
    cmd = ["bash", str(AS_ROOT / "scripts" / "complete-plan.sh"), rid, pos[1], pos[2],
           "--by-research", rid, "--owner-token", env["owner_token"]]
    if opts.get("no-commit"):
        cmd.append("--no-commit")
    r = subprocess.run(cmd, cwd=str(AS_ROOT.parent), capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stdout + r.stderr)
        die(f"research-close failed for plan:{rid} (close all children and fill report.md / Verification first)")
    out = {"plan_id": rid, "status": pos[1]}
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else r.stdout.strip())


def _append_run(exp_pkg, rec):
    runs_path = Path(exp_pkg) / "runs.jsonl"
    existing = runs_path.read_text(encoding="utf-8") if runs_path.is_file() else ""
    if existing and not existing.endswith("\n"):
        existing += "\n"
    line = json.dumps(rec, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    plan_index.atomic_write_text(runs_path, existing + line + "\n")


def verb_run_trial(args):
    clean_args, by_research, owner_token, _mt = parse_owner_flags(args)
    pos, opts = parse_kv_options(
        clean_args,
        ("--config-json", "--config-file", "--seed", "--question", "--note", "--hypothesis-id", "--label"),
        ("--holdout", "--no-commit", "--json"),
    )
    if len(pos) != 1:
        die("Usage: as.py run-trial <exp-id> (--config-json JSON | --config-file path) [--seed N] [--owner-token T] [--question text]")
    exp_id = norm_id(pos[0])
    token = opts.get("owner-token", [owner_token])[-1] if "owner-token" in opts else owner_token
    seed = None
    if "seed" in opts:
        sraw = opts["seed"][-1]
        if not re.fullmatch(r"-?\d+", sraw):
            die("--seed must be an integer")
        seed = int(sraw)
    hyp = opts.get("hypothesis-id", [None])[-1]
    if hyp is not None and not re.fullmatch(r"H\d+", hyp):
        die("--hypothesis-id must match H-N")

    as_root = AS_ROOT
    holdout = bool(opts.get("holdout"))
    with _lock():
        env_root_id, env_pkg, exp_pkg, raw_env = owning_envelope(as_root, exp_id)
        if env_pkg is None or raw_env is None:
            die(f"plan:{exp_id} has no budget envelope (set one up with envelope-init)")
        env = load_envelope_checked(env_pkg)
        if plan_index.plan_kind(exp_pkg) != "exp-plan":
            die(f"run-trial requires an exp-plan package (plan:{exp_id} is {plan_index.plan_kind(exp_pkg)})")
        if plan_index.progress_status(exp_pkg) != "active":
            die(f"plan:{exp_id} is not active (run-trial requires an active exp-plan)")
        if not token:
            token = str(env.get("owner_token", ""))
        try:
            if env_root_id != exp_id:
                check_plan_access(as_root, exp_id, by_research=by_research or env_root_id, owner_token=token, op="run-trial")
            else:
                if not token:
                    token = str(env.get("owner_token", ""))
                if not token or not hmac.compare_digest(str(token), str(env.get("owner_token", ""))):
                    raise OwnershipError(f"run-trial on enveloped plan:{exp_id} requires its --owner-token")
        except OwnershipError as exc:
            die(str(exc))

        if check_stop_file(env_pkg) or check_stop_file(exp_pkg):
            trigger_hard_stop(as_root, env_pkg, env, "user_stop", "STOP marker present in content/runs/STOP")
        ok_probe, probe_detail = probe_environment(as_root, env, env_pkg)
        if not ok_probe:
            trigger_hard_stop(as_root, env_pkg, env, "machine_unhealthy", probe_detail)
        check_envelope_budget(as_root, env_pkg, env)

        lim = env["limits"]
        if holdout and int(env["usage"].get("holdout_used", 0)) >= int(lim.get("max_holdout_evals", 3)):
            trigger_hard_stop(as_root, env_pkg, env, "budget_holdout", f"holdout evaluations reached limit {lim.get('max_holdout_evals')}")
        eval_argv = env.get("eval_command") or []
        if not eval_argv:
            die("envelope has no eval_command configured — set eval_command at envelope-init")
        workdir = Path(env["workdir"])

        canon_str, cfg_label = canonical_config(opts)
        cfg_hash = hashlib.sha256(canon_str.encode("utf-8")).hexdigest()
        tree_runs = collect_tree_runs(as_root, env_root_id)
        for r in tree_runs:
            rkey = r.get("config_canon_hash") or r.get("config_hash")
            if rkey != cfg_hash:
                continue
            if r.get("status") in ("crash", "timeout"):
                die(f"duplicate failed config refused (already {r.get('status')} as {r.get('run_id')}); choose a new configuration — no budget charged")
            if seed is not None and r.get("seed") == seed and not r.get("holdout"):
                die(f"duplicate (config, seed={seed}) already evaluated as {r.get('run_id')} — refused without charging budget")

        exp_runs = load_runs_file(exp_pkg / "runs.jsonl")
        run_id, run_dir = next_trial_ids(exp_pkg, exp_runs)
        run_dir.mkdir(parents=True, exist_ok=True)
        ensure_content_entry(exp_pkg, "content/runs/", "Raw trial logs, per-trial configs and snapshots", "local", writer="script", status="active")
        (run_dir / "config.json").write_text(canon_str + "\n", encoding="utf-8")

        pm = env.get("primary_metric") or "score"
        direction = env.get("direction", "higher")
        question = (opts.get("question", [opts.get("note", [cfg_label[:80]])[-1]])[-1]).replace("\n", " ").strip()
        note_base = opts.get("note", [question])[-1].replace("\n", " ").strip()

        pre_mismatch = check_eval_surface(env)
        if pre_mismatch:
            still = restore_eval_surface(env, pre_mismatch)
            env["usage"]["trials_used"] = int(env["usage"].get("trials_used", 0)) + 1
            if holdout:
                env["usage"]["holdout_used"] = int(env["usage"].get("holdout_used", 0)) + 1
            save_envelope(env_pkg, env)
            rec = {
                "run_id": run_id, "plan_id": exp_id, "status": "invalid",
                "question": question, "config": cfg_label, "config_hash": cfg_hash, "config_canon_hash": cfg_hash,
                "metrics": {}, "duration_s": 0.0, "eval_surface_ok": False, "tamper_detected": True,
                "note": f"eval_surface modified before run; restore {'succeeded' if not still else 'FAILED'}: {', '.join(pre_mismatch)}",
                "created": today(), "recorded_by": "run-trial",
            }
            if seed is not None:
                rec["seed"] = seed
            if holdout:
                rec["holdout"] = True
            _append_run(exp_pkg, rec)
            plan_index.render_rounds_for_pkg(exp_pkg)
            plan_index.rebuild_plan_view(as_root)
            commit_paths = [rel_in_ledger(exp_pkg), rel_in_ledger(env_pkg / "content_index.md"), rel_in_ledger(envelope_path(env_pkg)), "plan.md"]
            _commit(f"run: trial {run_id} invalid tamper", commit_paths, no_commit=bool(opts.get("no-commit")))
            if still:
                trigger_hard_stop(as_root, env_pkg, env, "eval_surface_unrecoverable", f"eval_surface still mismatched after git restore: {', '.join(still)}")
            out = {"run_id": run_id, "plan_id": exp_id, "status": "invalid", "note": rec["note"], "trial_charged": True}
            print(json.dumps(out, ensure_ascii=False) if opts.get("json") else f"{run_id} invalid: {rec['note']}")
            return

        env["usage"]["trials_used"] = int(env["usage"].get("trials_used", 0)) + 1
        if holdout:
            env["usage"]["holdout_used"] = int(env["usage"].get("holdout_used", 0)) + 1
        save_envelope(env_pkg, env)
        dirty_before = git_dirty_tracked(workdir)
        parent_commit = git_head_in(workdir)
        allowed = env.get("allowed_edit_paths") or []
        pre_map = snapshot_allowed_files(workdir, allowed, run_dir)

    argv = [
        str(a).replace("{config}", str(run_dir / "config.json")).replace("{seed}", str(seed if seed is not None else ""))
        .replace("{out}", str(run_dir / "metrics.json")).replace("{run_dir}", str(run_dir))
        for a in eval_argv
    ]
    timeout_s = max(1.0, min(float(lim["per_trial_timeout_s"]), float(lim["max_wall_clock_s"]) - elapsed_wall_s(env)))
    tenv = dict(os.environ)
    tenv.update({
        "AGENTSPACE_TRIAL_CONFIG": str(run_dir / "config.json"),
        "AGENTSPACE_TRIAL_OUT": str(run_dir / "metrics.json"),
        "AGENTSPACE_SEED": str(seed if seed is not None else ""),
        "AGENTSPACE_PLAN_ID": exp_id,
        "AGENTSPACE_RUN_ID": run_id,
    })
    log_path = run_dir / "run.log"
    timed_out = False
    t0 = time.time()
    with open(log_path, "wb") as logf:
        proc = subprocess.Popen(argv, cwd=str(workdir), stdout=logf, stderr=subprocess.STDOUT, env=tenv, start_new_session=True)
        try:
            rc = proc.wait(timeout=timeout_s)
        except subprocess.TimeoutExpired:
            timed_out = True
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
            try:
                proc.wait(timeout=10)
            except Exception:
                pass
            rc = proc.returncode if proc.returncode is not None else -signal.SIGKILL
    duration_s = time.time() - t0

    with _lock():
        env = load_envelope_checked(env_pkg)
        post_mismatch = check_eval_surface(env)
        still_bad = restore_eval_surface(env, post_mismatch) if post_mismatch else []
        tamper = bool(post_mismatch)
        raw_log = log_path.read_bytes()[-2 * 1024 * 1024:] if log_path.stat().st_size > 2 * 1024 * 1024 else log_path.read_bytes()
        log_text = raw_log.decode("utf-8", errors="replace")

        val = None
        if not timed_out and rc == 0 and not tamper:
            val = extract_metric(log_text, run_dir, env)

        if tamper:
            status = "invalid"
            note = f"eval_surface changed during trial (restored={not still_bad}); metric discarded"
        elif timed_out:
            status = "timeout"
            note = f"exceeded timeout {timeout_s:.1f}s"
        elif rc != 0:
            status = "crash"
            last_lines = [l.strip() for l in log_text.splitlines() if l.strip()][-1:]
            note = f"exit code {rc}" + (f": {last_lines[0][:120]}" if last_lines else "")
        elif val is None:
            status = "invalid"
            note = f"completed exit 0 but primary metric {pm!r} not found in log/metrics.json"
        else:
            prior_keeps = []
            for r in load_runs_file(exp_pkg / "runs.jsonl"):
                if r.get("status") != "keep" or r.get("holdout"):
                    continue
                mv = (r.get("metrics") or {}).get(pm)
                if isinstance(mv, (int, float)) and not isinstance(mv, bool) and math.isfinite(mv):
                    prior_keeps.append(float(mv))
            if not prior_keeps:
                status = "keep"
            elif (direction == "higher" and val > max(prior_keeps)) or (direction == "lower" and val < min(prior_keeps)):
                status = "keep"
            else:
                status = "discard"
            note = f"{note_base or pm} ({pm}={val:.6g})"

        dirty_after = git_dirty_tracked(workdir)
        reverted_disallowed = []
        non_allowed_dirty = [p for p in sorted(dirty_after - dirty_before) if not _is_allowed_path(p, allowed)]
        if non_allowed_dirty and env.get("git_workdir"):
            subprocess.run(["git", "-C", str(workdir), "checkout", "--"] + non_allowed_dirty, capture_output=True, text=True, timeout=20)
            reverted_disallowed = non_allowed_dirty

        result_commit = git_head_in(workdir)
        committed_sha = None
        if status == "keep" and env.get("commit_trials") and env.get("git_workdir") and not holdout:
            p = subprocess.run(["git", "-C", str(workdir), "diff", "--name-only"], capture_output=True, text=True, timeout=10)
            changed_allowed = [x for x in p.stdout.splitlines() if _is_allowed_path(x, allowed)]
            unt = subprocess.run(["git", "-C", str(workdir), "ls-files", "--others", "--exclude-standard"], capture_output=True, text=True, timeout=10)
            changed_allowed += [x for x in unt.stdout.splitlines() if _is_allowed_path(x, allowed)]
            changed_allowed = sorted(set(changed_allowed))
            if changed_allowed:
                msg = f"research trial {run_id}"
                cc = subprocess.run(["bash", str(as_root / "scripts" / "commit-check.sh"), str(workdir), msg], cwd=str(workdir), capture_output=True, text=True)
                if cc.returncode == 0:
                    subprocess.run(["git", "-C", str(workdir), "add", "--"] + changed_allowed, check=False)
                    cm = subprocess.run(["git", "-C", str(workdir), "commit", "-q", "-m", msg, "--"] + changed_allowed, capture_output=True, text=True)
                    if cm.returncode == 0:
                        committed_sha = git_head_in(workdir)
                        result_commit = committed_sha
                    else:
                        status = "invalid"
                        note += "; git commit failed"
                else:
                    status = "invalid"
                    note += "; commit-check refused trial commit"
        if status != "keep" and env.get("revert_on_discard", True):
            rollback_allowed_files(workdir, allowed, pre_map, run_dir)
            result_commit = git_head_in(workdir)
        shutil.rmtree(str(run_dir / "_pre"), ignore_errors=True)

        machine_hint = (rc in (-9, -signal.SIGKILL) or "No space left on device" in log_text)
        machine_bad = None
        if machine_hint:
            ok_m, m_detail = probe_environment(as_root, env, env_pkg)
            if not ok_m:
                machine_bad = m_detail

        metrics = {pm: val} if (val is not None and status != "invalid" and not tamper) else ({} if status in ("crash", "timeout", "invalid") else {pm: val})
        if status in ("invalid",) and val is not None and tamper:
            metrics = {}
        rec = {
            "run_id": run_id, "plan_id": exp_id, "status": status,
            "question": question, "config": cfg_label, "config_hash": cfg_hash, "config_canon_hash": cfg_hash,
            "config_canonical": canon_str[:16384],
            "metrics": metrics, "duration_s": round(duration_s, 3), "exit_code": rc,
            "eval_surface_ok": not tamper, "tamper_detected": tamper,
            "artifacts": [{"path": rel_in_ledger(log_path), "sha256": sha256_file(log_path)}],
            "note": note[:300], "created": today(), "recorded_by": "run-trial",
        }
        if val is not None and status != "invalid":
            rec["primary_metric"] = pm
        if seed is not None:
            rec["seed"] = seed
        if hyp is not None:
            rec["hypothesis_id"] = hyp
        if holdout:
            rec["holdout"] = True
        if reverted_disallowed:
            rec["reverted_disallowed_paths"] = reverted_disallowed
        if parent_commit:
            rec["parent_commit"] = parent_commit
        if result_commit:
            rec["result_commit"] = result_commit

        _append_run(exp_pkg, rec)
        plan_index.render_rounds_for_pkg(exp_pkg)
        plan_index.rebuild_plan_view(as_root)
        commit_paths = [rel_in_ledger(exp_pkg), rel_in_ledger(envelope_path(env_pkg)), "plan.md"]
        _commit(f"run: trial {run_id} {status}", commit_paths, no_commit=bool(opts.get("no-commit")))
        if machine_bad:
            trigger_hard_stop(as_root, env_pkg, env, "machine_unhealthy", machine_bad)

    out = {
        "run_id": run_id, "plan_id": exp_id, "status": status,
        "metric": pm if (pm in metrics) else None, "value": metrics.get(pm),
        "duration_s": round(duration_s, 3), "trial_charged": True,
        "trials_used": env["usage"]["trials_used"], "max_trials": env["limits"]["max_trials"],
    }
    if opts.get("json"):
        print(json.dumps(out, ensure_ascii=False))
    else:
        mv = f" {pm}={metrics[pm]}" if pm in metrics else ""
        print(f"{run_id} {status}{mv} (trials {out['trials_used']}/{out['max_trials']}, duration {out['duration_s']:.2f}s)")


def verb_eval_surface_check(args):
    clean_args, _br, _tok, _mt = parse_owner_flags(args)
    pos, opts = parse_kv_options(clean_args, (), ("--no-restore", "--json", "--no-commit"))
    if len(pos) != 1:
        die("Usage: eval-surface-check <plan-id> [--no-restore] [--json]")
    _er, env_pkg, _ep, _raw = owning_envelope(AS_ROOT, norm_id(pos[0]))
    if env_pkg is None:
        die(f"plan:{pos[0]} has no budget envelope")
    with _lock():
        env = load_envelope_checked(env_pkg)
        mm = check_eval_surface(env)
        still = mm if opts.get("no-restore") else (restore_eval_surface(env, mm) if mm else [])
    out = {"plan_id": env["plan"], "ok": not mm, "mismatches": mm, "unrestored": still}
    print(json.dumps(out, ensure_ascii=False) if opts.get("json") else (f"eval_surface ok ({len(env.get('eval_surface') or {})} files)" if not mm else f"eval_surface mismatches {mm} (restored={not still})"))
    if mm and not opts.get("no-restore") and not still:
        _commit(f"eval: restore surface {env['plan']}", [rel_in_ledger(env_pkg / "content_index.md")], no_commit=True)


def _t_crit(df):
    return T_CRIT_95.get(df, 1.96) if df <= 30 else 1.96


def _cfg_key(r):
    return r.get("config_canon_hash") or r.get("config_hash") or r.get("config") or r.get("run_id")


def _mean(vals):
    return statistics.mean(vals) if vals else None


def _summarize_group(base_rows, cand_triples, base_value, direction, min_seeds, min_delta, paired):
    sign = 1.0 if direction == "higher" else -1.0
    vals = [v for _, v, _s in cand_triples]
    cseeds = {s for _, _, s in cand_triples if s is not None}
    out = {
        "candidate_run_ids": [r for r, _v, _s in cand_triples],
        "candidate_count": len(vals),
        "candidate_mean": _mean(vals) if vals else None,
        "candidate_std": (statistics.stdev(vals) if len(vals) > 1 else 0.0) if vals else None,
        "delta": None, "ci_low": None, "ci_high": None, "se": None, "mde_80": None,
        "mode": "legacy-unpaired",
        "effective_seeds": len(cseeds) if cseeds else len(vals),
        "baseline_value": base_value,
    }
    reasons = []

    if not paired:
        if not vals or base_value is None:
            return {**out, "verdict": "inconclusive", "reasons": ["no candidate keep runs with numeric metric or baseline missing"]}
        cm = out["candidate_mean"]
        delta = (cm - base_value) * sign
        out["delta"] = delta
        eff = out["effective_seeds"]
        if eff < min_seeds:
            v = "inconclusive"
            reasons.append(f"candidate seed/sample count {eff} below required min_seeds {min_seeds}")
        elif delta >= min_delta and delta > 0:
            v = "adopt"
            reasons.append(f"candidate mean improves over baseline by {delta:.6g} (>= min_delta {min_delta}) across {eff} sample(s)/seed(s)")
        elif delta < 0:
            v = "reject"
            reasons.append(f"candidate mean is worse than baseline by {abs(delta):.6g}")
        else:
            v = "inconclusive"
            reasons.append(f"improvement {delta:.6g} below required min_delta {min_delta}; rerun with more seeds or different change")
        out["verdict"] = v
        out["reasons"] = reasons
        return out

    # Paired mode
    bmap = {}
    for s, v in base_rows:
        if s is not None:
            bmap.setdefault(s, []).append(v)
    bmeans = {s: _mean(vs) for s, vs in bmap.items()}
    cmap = {}
    for _rid, v, s in cand_triples:
        if s is not None:
            cmap.setdefault(s, []).append(v)
    cmeans = {s: _mean(vs) for s, vs in cmap.items()}
    common = sorted(set(bmeans) & set(cmeans))

    if len(common) >= 2:
        diffs = [(cmeans[s] - bmeans[s]) * sign for s in common]
        n = len(diffs)
        md = _mean(diffs)
        sd = statistics.stdev(diffs) if n > 1 else 0.0
        se = sd / math.sqrt(n)
        tc = _t_crit(n - 1)
        ci_low = md - tc * se
        ci_high = md + tc * se
        out.update({"mode": "paired-by-seed", "effective_seeds": n, "delta": md, "se": se, "ci_low": ci_low, "ci_high": ci_high})
        if se > 0:
            out["mde_80"] = (tc + 0.842) * se
        if n < min_seeds:
            verdict = "inconclusive"
            reasons.append(f"paired seed count {n} below min_seeds {min_seeds}")
        elif ci_low > 0 and ci_low >= min_delta:
            verdict = "adopt"
            reasons.append(f"paired 95% CI [{ci_low:.6g}, {ci_high:.6g}] exceeds min_delta {min_delta} (mean improvement {md:.6g} over {n} seeds)")
        elif ci_high < min_delta:
            verdict = "reject"
            reasons.append(f"paired 95% CI [{ci_low:.6g}, {ci_high:.6g}] lies entirely below min_delta {min_delta}")
        else:
            verdict = "inconclusive"
            reasons.append(f"paired 95% CI [{ci_low:.6g}, {ci_high:.6g}] overlaps threshold min_delta {min_delta} — add seeds or improve effect")
        out["verdict"] = verdict
        out["reasons"] = reasons
        return out

    # Fallback modes when seeds do not overlap enough
    cvals = [v for _, v, _s in cand_triples]
    base_vals = [v for _s, v in base_rows]
    if len(cvals) < 2 or not base_vals:
        out["mode"] = "paired-insufficient-data"
        out["verdict"] = "inconclusive"
        out["reasons"] = ["fewer than 2 candidate runs or baseline runs available for variance estimate; rerun on shared seeds"]
        return out

    if len(base_vals) >= 2:
        nc, nb = len(cvals), len(base_vals)
        mc = _mean(cvals)
        mb = _mean(base_vals)
        vc = statistics.variance(cvals) if nc > 1 else 0.0
        vb = statistics.variance(base_vals) if nb > 1 else 0.0
        se = math.sqrt(vc / nc + vb / nb)
        delta = (mc - mb) * sign
        # effective df (Welch) approximated conservatively by min(nc, nb) - 1 for small samples
        df = max(1, min(nc, nb) - 1)
        tc = _t_crit(df)
        out["mode"] = "welch-two-sample"
        out["effective_seeds"] = min(len(cseeds) if cseeds else nc, len(base_vals))
    else:
        mc = _mean(cvals)
        se = statistics.stdev(cvals) / math.sqrt(len(cvals))
        delta = (mc - base_vals[0]) * sign
        df = len(cvals) - 1
        tc = _t_crit(df)
        out["mode"] = "one-sample-vs-single-reference"
        out["effective_seeds"] = len(cseeds) if cseeds else len(cvals)
        reasons.append("baseline has only one run so its variance is not estimated; prefer rerunning reference across seed_list")

    ci_low = delta - tc * se
    ci_high = delta + tc * se
    eff = out["effective_seeds"]
    out.update({"delta": delta, "se": se, "ci_low": ci_low, "ci_high": ci_high})
    if se > 0:
        out["mde_80"] = (tc + 0.842) * se
    if eff < min_seeds:
        verdict = "inconclusive"
        reasons.append(f"effective seed count {eff} below min_seeds {min_seeds}")
    elif ci_low > 0 and ci_low >= min_delta:
        verdict = "adopt"
        reasons.append(f"95% CI [{ci_low:.6g}, {ci_high:.6g}] ({out['mode']}) exceeds min_delta {min_delta}")
    elif ci_high < min_delta:
        verdict = "reject"
        reasons.append(f"95% CI [{ci_low:.6g}, {ci_high:.6g}] lies below min_delta {min_delta}")
    else:
        verdict = "inconclusive"
        reasons.append(f"95% CI [{ci_low:.6g}, {ci_high:.6g}] overlaps min_delta {min_delta}")
    out["verdict"] = verdict
    out["reasons"] = reasons
    return out


def compute_check_decision(pid, pkg, opts):
    pid = norm_id(pid)
    runs = load_runs_file(Path(pkg) / "runs.jsonl")
    include_holdout = bool(opts.get("include-holdout"))
    if not include_holdout:
        runs = [r for r in runs if not r.get("holdout")]
    baseline_id = opts.get("baseline", [""])[-1]
    if not baseline_id:
        die("check-decision requires --baseline <run_id>")
    base_idx = None
    base_run = None
    for i, r in enumerate(runs):
        if r.get("run_id") == baseline_id:
            base_idx, base_run = i, r
            break
    env = None
    if opts.get("envelope"):
        env_val = opts["envelope"][-1]
        if env_val and str(env_val).isdigit():
            target_pkg = plan_index.find_pkg(AS_ROOT, norm_id(env_val))
            env = load_envelope_checked(target_pkg) if target_pkg is not None else None
        else:
            _eid, env_pkg, _, _ = owning_envelope(AS_ROOT, pid)
            env = load_envelope_checked(env_pkg) if env_pkg is not None else None
    metric = (opts.get("metric") or [None])[-1] or (env or {}).get("primary_metric") or (base_run or {}).get("primary_metric") or ""
    direction = (opts.get("direction") or [None])[-1] or (env or {}).get("direction", "higher")
    paired = bool(opts.get("paired") or "envelope" in opts)
    default_seeds = int((env or {}).get("limits", {}).get("min_seeds", 1 if not paired else 3))
    default_delta = float((env or {}).get("limits", {}).get("min_delta", 0.0))
    min_seeds = _opt_int(opts, "min-seeds", default_seeds) if "min-seeds" in opts else default_seeds
    min_delta = _opt_float(opts, "min-delta", default_delta) if "min-delta" in opts else default_delta

    base_val = None
    if base_run is not None and metric:
        v = (base_run.get("metrics") or {}).get(metric)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
            base_val = float(v)

    groups = {}
    order_g = []
    if base_run is not None and metric and base_val is not None:
        base_key = _cfg_key(base_run)
        base_rows = []
        for r in runs:
            if _cfg_key(r) == base_key and (r.get("status") == "keep" or r.get("run_id") == baseline_id):
                mv = (r.get("metrics") or {}).get(metric)
                if isinstance(mv, (int, float)) and not isinstance(mv, bool) and math.isfinite(mv):
                    base_rows.append((r.get("seed"), float(mv)))
        if not base_rows:
            base_rows = [(base_run.get("seed"), base_val)]

        cand_runs = []
        if "candidate" in opts:
            cid_arg = opts["candidate"][-1]
            cand_cfg = None
            for r in runs:
                if r.get("run_id") == cid_arg:
                    cand_cfg = _cfg_key(r)
                    break
            if cand_cfg is None:
                die(f"--candidate run {cid_arg} not found or lacks numeric metric")
            cand_runs = [r for r in runs if _cfg_key(r) == cand_cfg and r.get("status") == "keep" and (cand_cfg != base_key or r.get("run_id") == cid_arg)]
        elif "config-hash" in opts:
            want_h = opts["config-hash"][-1]
            cand_runs = [r for i, r in enumerate(runs) if i > base_idx and r.get("config_hash") == want_h and r.get("status") == "keep" and _cfg_key(r) != base_key]
        else:
            cand_runs = [r for i, r in enumerate(runs) if i > base_idx and r.get("status") == "keep" and _cfg_key(r) != base_key]

        for r in cand_runs:
            if not metric:
                continue
            mv = (r.get("metrics") or {}).get(metric)
            if not (isinstance(mv, (int, float)) and not isinstance(mv, bool) and math.isfinite(mv)):
                continue
            gk = _cfg_key(r) if paired else "__legacy_all__"
            if gk not in groups:
                groups[gk] = []
                order_g.append(gk)
            groups[gk].append((r["run_id"], float(mv), r.get("seed")))
    else:
        base_rows = []

    group_results = []
    for gk in order_g:
        sub = _summarize_group(base_rows, groups[gk], base_val, direction, min_seeds, min_delta, paired)
        sub["group_key"] = str(gk)[:64]
        group_results.append(sub)

    if not group_results:
        why = "baseline run not found or lacks numeric metric" if base_val is None else "no keep candidate runs after baseline carrying numeric metric"
        group_results = [{
            "group_key": "", "candidate_run_ids": [], "candidate_count": 0, "candidate_mean": None,
            "candidate_std": None, "delta": None, "ci_low": None, "ci_high": None, "se": None, "mde_80": None,
            "mode": "paired-by-seed" if paired else "legacy-unpaired", "effective_seeds": 0,
            "baseline_value": base_val, "verdict": "inconclusive", "reasons": [why],
        }]

    rank = {"adopt": 0, "inconclusive": 1, "reject": 2}
    best = sorted(group_results, key=lambda g: (rank.get(g["verdict"], 3), -(g["delta"] if g["delta"] is not None else -1e18)))[0]
    top = dict(best)
    top.update({
        "plan_id": pid, "metric": metric, "direction": direction,
        "baseline_run_id": baseline_id, "min_seeds": min_seeds, "min_delta": min_delta,
        "paired": paired, "groups": group_results,
        "note": "recommendation only — final decision stays with the user",
    })
    return top


def render_decision_text(out):
    verdict = out["verdict"]
    lines = [f"verdict: {verdict} (metric={out['metric']} direction={out['direction']} baseline={out.get('baseline_value')} candidate_mean={out.get('candidate_mean')} delta={out.get('delta')})"]
    for rs in out.get("reasons", []):
        lines.append(f"  - {rs}")
    if out.get("ci_low") is not None and out.get("ci_high") is not None:
        lines.append(f"  - 95% CI [{out['ci_low']:.6g}, {out['ci_high']:.6g}] mode={out.get('mode')}")
    for g in out.get("groups", [])[1:]:
        lines.append(f"  group {g['group_key'][:12]}: {g['verdict']} (delta={g['delta']} runs={','.join(g['candidate_run_ids'])})")
    return "\n".join(lines)


def handle_verb(cmd, args):
    if cmd == "envelope-init":
        return verb_envelope_init(args)
    if cmd == "envelope-status":
        return verb_envelope_status(args)
    if cmd == "envelope-check":
        return verb_envelope_check(args)
    if cmd == "envelope-stop":
        return verb_envelope_stop(args)
    if cmd == "envelope-resume":
        return verb_envelope_resume(args)
    if cmd == "research-new-child":
        return verb_research_new_child(args)
    if cmd == "run-trial":
        return verb_run_trial(args)
    if cmd == "eval-surface-check":
        return verb_eval_surface_check(args)
    if cmd == "research-iterate":
        rc = verb_research_iterate(args)
        if rc:
            raise SystemExit(rc)
        return None
    if cmd == "research-close-iteration":
        rc = verb_research_close_iteration(args)
        if rc:
            raise SystemExit(rc)
        return None
    if cmd == "research-complete-child":
        return verb_research_complete_child(args)
    if cmd == "research-close":
        return verb_research_close(args)
    die(f"unknown research verb: {cmd}")


RESEARCH_VERBS = (
    "envelope-init", "envelope-status", "envelope-check", "envelope-stop", "envelope-resume",
    "research-new-child", "run-trial", "eval-surface-check",
    "research-iterate", "research-close-iteration", "research-complete-child", "research-close",
)


def main():
    if len(sys.argv) < 2:
        sys.stderr.write("usage: research_lib.py <check-owner|run> ...\n")
        return 2
    cmd = sys.argv[1]
    args = sys.argv[2:]
    try:
        if cmd == "check-owner":
            clean, br, tok, mt = parse_owner_flags(args)
            if not clean:
                die("check-owner needs a plan id")
            op = "manage"
            if "--op" in clean:
                i = clean.index("--op")
                op = clean[i + 1] if i + 1 < len(clean) else op
            check_plan_access(AS_ROOT, clean[0], by_research=br, owner_token=tok, manual_takeover=mt, op=op)
            print("ok")
            return 0
        if cmd == "verify-parent":
            if not args:
                die("verify-parent needs a parent research-plan id")
            ppkg, _env = verify_research_parent_for_child(AS_ROOT, args[0], by_research=args[0], owner_token=os.environ.get("AS_RESEARCH_TOKEN", ""))
            with _lock():
                env2 = load_envelope_checked(ppkg)
                check_envelope_budget(AS_ROOT, ppkg, env2, need_child_slot=True)
            print("ok")
            return 0
        if cmd in RESEARCH_VERBS or cmd == "run":
            verb = args[0] if cmd == "run" else cmd
            vargs = args[1:] if cmd == "run" else args
            handle_verb(verb, vargs)
            return 0
        die(f"unknown command: {cmd}")
    except HardInterrupt as exc:
        sys.stderr.write(f"HARD INTERRUPT: {exc.code} — {exc.detail}\n")
        return 3 if exc.code == "machine_unhealthy" else 2
    except (OwnershipError, EnvelopeError) as exc:
        sys.stderr.write(f"error: {exc}\n")
        return 1
    except ValueError as exc:
        sys.stderr.write(f"error: {exc}\n")
        return 1


if __name__ == "__main__":
    sys.exit(main())
