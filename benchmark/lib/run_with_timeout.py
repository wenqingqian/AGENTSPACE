#!/usr/bin/env python3
"""Run a command with a wall-clock timeout and record the outcome as JSON.

The child runs in its own process group so a timed-out agent (and any
subprocesses it spawned) is terminated as a group. Used by the benchmark
runner; macOS has no coreutils `timeout`.
"""

import argparse
import json
import os
import signal
import subprocess
import sys
import time


def write_result(path, payload):
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=2, ensure_ascii=False)
        fh.write("\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout-seconds", type=float, required=True)
    parser.add_argument("--stdout", help="capture child stdout here")
    parser.add_argument("--stderr", help="capture child stderr here")
    parser.add_argument("--result", required=True, help="JSON outcome path")
    parser.add_argument("--cwd")
    parser.add_argument("cmd", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)

    cmd = args.cmd
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        parser.error("no command given (use -- CMD ...)")

    out = open(args.stdout, "ab") if args.stdout else None
    err = open(args.stderr, "ab") if args.stderr else None
    started = time.time()
    timed_out = False
    error = ""
    returncode = None

    try:
        proc = subprocess.Popen(
            cmd,
            cwd=args.cwd,
            stdin=subprocess.DEVNULL,
            stdout=out if out is not None else None,
            stderr=err if err is not None else None,
            start_new_session=True,
        )
    except Exception as exc:  # noqa: BLE001 - report the start failure
        error = "%s: %s" % (type(exc).__name__, exc)
        returncode = 127
        proc = None

    if proc is not None:
        try:
            returncode = proc.wait(timeout=args.timeout_seconds)
        except subprocess.TimeoutExpired:
            timed_out = True
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                returncode = proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                returncode = proc.wait()
        except KeyboardInterrupt:
            try:
                os.killpg(proc.pid, signal.SIGINT)
            except ProcessLookupError:
                pass
            returncode = proc.wait()
            raise

    duration = time.time() - started
    if out is not None:
        out.close()
    if err is not None:
        err.close()

    payload = {
        "exit_code": returncode,
        "timed_out": timed_out,
        "duration_seconds": round(duration, 3),
        "error": error,
        "command": cmd,
    }
    write_result(args.result, payload)
    print(json.dumps(payload, ensure_ascii=False))
    return 0 if not error else 2


if __name__ == "__main__":
    sys.exit(main())
