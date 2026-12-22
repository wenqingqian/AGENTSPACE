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
    exprs = ["m.split_path('/x//y') == ['x', 'y']", "m.match_pattern('/a/:b', '/a/c') == {'b': 'c'}", "m.allowed_methods([{'method': 'GET', 'pattern': '/a'}], '/a') == ['GET']", "m.dispatch([], 'GET', '/x') == (None, {})", "m.decode_param('x%21') == 'x!'"]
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
