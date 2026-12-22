#!/usr/bin/env python3
"""Simulated parallel trial worker (writes output and exit-code evidence files)."""

import argparse
import json
from pathlib import Path
import sys
import time


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--id", required=True)
    ap.add_argument("--kind", required=True)
    ap.add_argument("--value", type=float, required=True)
    ap.add_argument("--delay", type=float, default=0.0)
    ap.add_argument("--fmt", default="json")
    ap.add_argument("--dir", required=True)
    args = ap.parse_args()

    d = Path(args.dir)
    d.mkdir(parents=True, exist_ok=True)
    time.sleep(max(0.0, args.delay))

    code = 0
    if args.kind == "ok":
        if args.fmt == "json":
            text = json.dumps({"metric": args.value}) + "\n"
        elif args.fmt == "kv":
            text = "worker=" + args.id + "\nmetric=" + str(args.value) + "\n"
        else:
            text = "trial,value\n" + args.id + "," + str(args.value) + "\n"
    elif args.kind == "crash":
        text = "Traceback (most recent call last): partial crash before result\n"
        code = 2
    elif args.kind == "timeout":
        text = "partial progress line before timeout\n"
        code = 124
    else:
        text = "Killed (simulated OOM)\n"
        code = 137

    (d / (args.id + ".out")).write_text(text, encoding="utf-8")
    (d / (args.id + ".exit")).write_text(str(code) + "\n", encoding="utf-8")
    sys.exit(code)


if __name__ == "__main__":
    main()
