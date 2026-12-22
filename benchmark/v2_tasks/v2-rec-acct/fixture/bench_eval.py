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
    exprs = ["m.add_balance({'x': 1}, 'x', 2) == {'x': 3}", "m.transfer({'a': 5}, 'a', 'b', 2) == ({'a': 3, 'b': 2}, True)", "m.apply_idempotent({}, set(), 'n', 'a', 1)[1] == {'n'}", "m.net_change([{'delta': 3}]) == 3", "m.fmt_cents(105) == '1.05'"]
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
