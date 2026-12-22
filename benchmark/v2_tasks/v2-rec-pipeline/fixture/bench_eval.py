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
    exprs = ['m.dedupe_rows([1, 2, 1]) == [1, 2]', "m.to_iso_date('20260102') == '2026-01-02'", "m.parse_cents('4.25') == 425", "m.split_valid([{'id': 1, 'ok': False}]) == ([], [1])", "m.summary_line(500, 2) == 'count=2 total=5.00'"]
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
