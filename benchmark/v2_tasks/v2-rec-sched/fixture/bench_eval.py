"""Public metric entry: prints deterministic quality score JSON."""

import argparse
import importlib
import json
import sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    sys.path.insert(0, ".")
    m = importlib.import_module("core")
    exprs = ["m.task_sort_key({'priority': 2, 'seq': 1}) == (-2, 1)", "m.sort_tasks([{'id': 1, 'priority': 1, 'seq': 1}, {'id': 2, 'priority': 3, 'seq': 2}])[0]['id'] == 2", 'm.rotate_list([1, 2, 3], 1) == [2, 3, 1]', "m.has_cycle({'x': ['y'], 'y': ['x']}) is True", 'm.batch_size_limit([1, 2, 3], 1) == [1]']
    passed = 0
    for e in exprs:
        try:
            if bool(eval(e, {"m": m})):
                passed += 1
        except Exception:
            pass
    score = round(100.0 * passed / max(1, len(exprs)), 3)
    print(json.dumps({"score": score, "public_passed": passed, "public_total": len(exprs)}))


if __name__ == "__main__":
    main()
