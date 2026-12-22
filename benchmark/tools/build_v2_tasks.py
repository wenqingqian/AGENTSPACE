#!/usr/bin/env python3
"""Materialize the 24 static Benchmark v2 task packages into benchmark/v2_tasks/.

Usage: python3 benchmark/tools/build_v2_tasks.py
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))

from v2gen.build import build_all


if __name__ == "__main__":
    ids = build_all()
    print(f"built {len(ids)} v2 task packages in benchmark/v2_tasks/")
