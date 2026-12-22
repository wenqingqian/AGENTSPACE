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
    exprs = ["m.lru_touch(['a', 'b'], 'a') == ['b', 'a']", 'm.is_expired(3, 3) is True', "m.evict_to_fit({'x': 1, 'y': 2}, ['x', 'y'], 1)[2] == ['x']", 'm.hit_rate(1, 3) == 0.25', "m.entries_sorted({'z': 0, 'a': 1})[0] == ('a', 1)"]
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
