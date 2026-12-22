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
    exprs = ["m.deep_merge({'a': {'b': 1}}, {'a': {'c': 2}}) == {'a': {'b': 1, 'c': 2}}", "m.coerce_value('false') is False", "m.get_path({'x': {'y': 3}}, 'x.y') == 3", "m.apply_kv({}, ['a.b=5']) == {'a': {'b': 5}}", "m.redact({'secret': 1}) == {'secret': '***'}"]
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
