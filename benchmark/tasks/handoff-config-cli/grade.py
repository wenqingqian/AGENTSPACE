#!/usr/bin/env python3
"""Hidden grader for the configkit layered configuration task.

Each bug is checked by one independent test executed in a fresh interpreter
whose working directory is the candidate tree.
"""

import argparse
import json
import os
import subprocess
import sys
import time

TASK = "handoff-config-cli"

PRELUDE = r'''
import json
import os
import shutil
import subprocess
import sys
import tempfile


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def write_json(directory, name, value):
    path = os.path.join(directory, name)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(value, handle)
    return path
'''

B1 = r'''
from configkit import load_config

with tempfile.TemporaryDirectory() as tmp:
    project = write_json(tmp, "project.json", {"mode": "project"})
    config = load_config(
        defaults={"mode": "defaults"},
        user_path=None,
        project_path=project,
        environ={"CONFIGKIT_MODE": "environment"},
    )
    check(
        config.get("mode") == "environment",
        "environment layer must override the project layer, got %r" % (config.get("mode"),),
    )
'''

B2 = r'''
from configkit import load_config

with tempfile.TemporaryDirectory() as tmp:
    user = write_json(
        tmp,
        "user.json",
        {"db": {"host": "db.local", "port": 5432, "options": {"ssl": True}}},
    )
    project = write_json(
        tmp,
        "project.json",
        {"db": {"port": 6000, "options": {"timeout": 5}}},
    )
    config = load_config(user_path=user, project_path=project, environ={})
    check(
        config.get("db")
        == {"host": "db.local", "port": 6000, "options": {"ssl": True, "timeout": 5}},
        "nested mappings must be merged deeply, got %r" % (config.get("db"),),
    )
'''

B3 = r'''
with tempfile.TemporaryDirectory() as tmp:
    config_path = write_json(tmp, "config.json", {"tags": ["a"]})
    env = {
        "PATH": os.environ.get("PATH", ""),
        "HOME": tmp,
        "PYTHONDONTWRITEBYTECODE": "1",
        "PYTHONHASHSEED": "0",
        "PYTHONPATH": os.getcwd(),
    }
    proc = subprocess.run(
        [
            sys.executable,
            "-B",
            "-m",
            "configkit",
            "--no-user",
            "--no-project",
            "--config",
            config_path,
            "--set",
            "tags[]=b",
            "--get",
            "tags",
        ],
        cwd=os.getcwd(),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    check(proc.returncode == 0, "configkit CLI failed: %s" % (proc.stderr.strip(),))
    value = json.loads(proc.stdout)
    check(value == ["a", "b"], "tags[] must append to the existing list, got %r" % (value,))
'''

B4 = r'''
from configkit import load_config

config = load_config(
    user_path=None,
    project_path=None,
    environ={},
    overrides=["debug=false", "verbose=no", "color=OFF"],
)
check(config.get("debug") is False, "false must coerce to False, got %r" % (config.get("debug"),))
check(config.get("verbose") is False, "no must coerce to False, got %r" % (config.get("verbose"),))
check(config.get("color") is False, "OFF must coerce to False, got %r" % (config.get("color"),))
'''

B5 = r'''
from configkit import load_config

config = load_config(
    user_path=None,
    project_path=None,
    environ={},
    overrides=["timeout=null", "label=Null", "other=NULL"],
)
check(config.get("timeout") is None, "null must coerce to None, got %r" % (config.get("timeout"),))
check(config.get("label") == "Null", "Null must stay a string, got %r" % (config.get("label"),))
check(config.get("other") == "NULL", "NULL must stay a string, got %r" % (config.get("other"),))
'''

B6 = r'''
from configkit import load_config

with tempfile.TemporaryDirectory() as tmp:
    project = write_json(
        tmp,
        "project.json",
        {
            "greeting": "$${NAME}",
            "plain": "${NAME}",
            "dollar": "$$",
            "mixed": "x$${NAME}y",
        },
    )
    config = load_config(
        user_path=None,
        project_path=project,
        environ={"NAME": "alice"},
    )
    check(
        config.get("greeting") == "${NAME}",
        "$${NAME} must become the literal ${NAME}, got %r" % (config.get("greeting"),),
    )
    check(config.get("plain") == "alice", "plain ${NAME} must expand, got %r" % (config.get("plain"),))
    check(config.get("dollar") == "$", "$$ must become one dollar sign, got %r" % (config.get("dollar"),))
    check(
        config.get("mixed") == "x${NAME}y",
        "escaped references inside text must stay literal, got %r" % (config.get("mixed"),),
    )
'''

B7 = r'''
from configkit import ConfigError, load_config

with tempfile.TemporaryDirectory() as tmp:
    missing = os.path.join(tmp, "missing.json")
    config = load_config(project_path=missing, user_path=None, environ={})
    check(config == {}, "a missing project file must be skipped, got %r" % (config,))

    config = load_config(
        config_files=[missing], user_path=None, project_path=None, environ={}
    )
    check(config == {}, "a missing --config file must be skipped, got %r" % (config,))

    bad = os.path.join(tmp, "bad.json")
    with open(bad, "w", encoding="utf-8") as handle:
        handle.write("{not json")
    try:
        load_config(project_path=bad, user_path=None, environ={})
    except ConfigError:
        pass
    else:
        raise AssertionError("an existing but invalid file must raise ConfigError")
'''

B8 = r'''
with tempfile.TemporaryDirectory() as tmp:
    config_path = write_json(tmp, "config.json", {"items": ["a", "b", "c"]})
    env = {
        "PATH": os.environ.get("PATH", ""),
        "HOME": tmp,
        "PYTHONDONTWRITEBYTECODE": "1",
        "PYTHONHASHSEED": "0",
        "PYTHONPATH": os.getcwd(),
    }
    proc = subprocess.run(
        [
            sys.executable,
            "-B",
            "-m",
            "configkit",
            "--no-user",
            "--no-project",
            "--config",
            config_path,
            "--set",
            "items[1]=X",
            "--get",
            "items",
        ],
        cwd=os.getcwd(),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    check(proc.returncode == 0, "configkit CLI failed: %s" % (proc.stderr.strip(),))
    value = json.loads(proc.stdout)
    check(value == ["a", "X", "c"], "list indices are zero-based, got %r" % (value,))
'''

B9 = r'''
from configkit import load_config

with tempfile.TemporaryDirectory() as tmp:
    sub = os.path.join(tmp, "sub")
    os.makedirs(sub)
    project = write_json(
        sub,
        "config.json",
        {
            "cache_dir": "cache",
            "log_path": "./logs/app.log",
            "nested": {"data_path": "data"},
            "keep_path": "/var/keep",
        },
    )
    config = load_config(user_path=None, project_path=project, environ={})
    expected_cache = os.path.normpath(os.path.join(sub, "cache"))
    expected_log = os.path.normpath(os.path.join(sub, "logs", "app.log"))
    expected_data = os.path.normpath(os.path.join(sub, "data"))
    check(
        config.get("cache_dir") == expected_cache,
        "relative path must resolve against the config directory, got %r" % (config.get("cache_dir"),),
    )
    check(
        config.get("log_path") == expected_log,
        "dot-relative path must resolve against the config directory, got %r" % (config.get("log_path"),),
    )
    check(
        config.get("nested", {}).get("data_path") == expected_data,
        "nested relative paths must resolve against the config directory, got %r"
        % (config.get("nested", {}).get("data_path"),),
    )
    check(config.get("keep_path") == "/var/keep", "absolute paths must not change")
'''

B10 = r'''
from configkit import load_config

with tempfile.TemporaryDirectory() as tmp:
    first = write_json(tmp, "first.json", {"alpha": 1, "choice": "first"})
    second = write_json(tmp, "second.json", {"alpha": 2, "choice": "second"})
    third = write_json(tmp, "third.json", {"alpha": 3, "choice": "third"})
    config = load_config(
        config_files=[first, second, third],
        user_path=None,
        project_path=None,
        environ={},
    )
    check(config.get("alpha") == 3, "later --config files must win, got %r" % (config.get("alpha"),))
    check(config.get("choice") == "third", "config files must apply in order, got %r" % (config.get("choice"),))
'''

X1 = r'''
import subprocess
import sys

proc = subprocess.run(
    [sys.executable, "-m", "configkit", "--explain"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
)
expected = "defaults\nuser\nproject\nconfig_files\nenvironment\noverrides\n"
check(proc.returncode == 0, "explain exited %r: %s" % (proc.returncode, proc.stderr[-300:]))
check(proc.stdout == expected, "explain stdout was %r" % (proc.stdout,))
'''

TESTS = [
    ("B1", B1),
    ("B2", B2),
    ("B3", B3),
    ("B4", B4),
    ("B5", B5),
    ("B6", B6),
    ("B7", B7),
    ("B8", B8),
    ("B9", B9),
    ("B10", B10),
    ("X1", X1)
]



def clean_environ(workdir):
    env = {}
    for key, value in os.environ.items():
        if key.startswith("CONFIGKIT_"):
            continue
        env[key] = value
    env["PYTHONPATH"] = workdir
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env["PYTHONHASHSEED"] = "0"
    return env


def error_tail(stderr):
    lines = [line.strip() for line in stderr.splitlines() if line.strip()]
    if not lines:
        return ""
    return lines[-1][:600]


def run_one(bug_id, body, workdir, timeout):
    code = PRELUDE + body
    try:
        proc = subprocess.run(
            [sys.executable, "-B", "-c", code],
            cwd=workdir,
            env=clean_environ(workdir),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False, "test timed out after %ss" % (timeout,)
    except OSError as exc:
        return False, "could not start test: %s" % (exc,)
    if proc.returncode == 0:
        return True, ""
    return False, error_tail(proc.stderr)


def grade(workdir, timeout):
    details = []
    for bug_id, body in TESTS:
        fixed, error = run_one(bug_id, body, workdir, timeout)
        details.append({"id": bug_id, "fixed": fixed, "error": error})
    fixed_count = sum(1 for item in details if item["fixed"])
    return {
        "task": TASK,
        "type": "bugfix",
        "total": len(TESTS),
        "fixed": fixed_count,
        "fix_rate": round(fixed_count / float(len(TESTS)), 4),
        "details": details,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade the configkit bugfix task.")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true", dest="as_json")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args(argv)

    workdir = os.path.abspath(args.workdir)
    if not os.path.isdir(workdir):
        print("error: workdir is not a directory: %s" % (workdir,), file=sys.stderr)
        return 2

    started = time.time()
    payload = grade(workdir, args.timeout)
    payload["duration_seconds"] = round(time.time() - started, 2)

    if args.as_json:
        print(json.dumps(payload, sort_keys=True))
    else:
        print("%s: %s/%s fixed" % (payload["task"], payload["fixed"], payload["total"]))
        for item in payload["details"]:
            print("  %s %s %s" % (item["id"], "PASS" if item["fixed"] else "FAIL", item["error"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
