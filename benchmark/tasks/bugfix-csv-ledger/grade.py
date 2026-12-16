#!/usr/bin/env python3
"""Hidden grader for the bugfix-csv-ledger benchmark task.

Each check corresponds to exactly one bug id and exercises the documented
public API. Checks are independent: a failure in one never prevents the rest
from running.

Usage:
  python3 grade.py --workdir DIR --json
  python3 grade.py --workdir DIR --measure-baseline --json
"""

import argparse
import datetime
import json
import os
import sys
import time
import traceback
from decimal import Decimal

TASK_ID = "bugfix-csv-ledger"
BUG_IDS = ["B%d" % number for number in range(1, 11)]


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def load_package(workdir):
    workdir = os.path.abspath(workdir)
    if not os.path.isdir(workdir):
        raise RuntimeError("workdir is not a directory: %s" % workdir)
    sys.path.insert(0, workdir)
    import ledger  # noqa: PLC0415 - imported from the candidate tree

    return ledger


def check_b1(led):
    """A doubled quote inside a quoted field is one literal quote."""
    text = 'date,description,amount\n2024-01-01,"He said ""hi""",10.00\n'

    records = led.parse_csv(text)
    require(len(records) == 2, "expected header plus one record, got %r" % (records,))
    require(
        records[1][1] == 'He said "hi"',
        "escaped quotes were not unescaped: %r" % (records[1][1],),
    )
    require(len(records[1]) == 3, "the quoted field changed the field count")

    result = led.import_statement(text)
    require(len(result.rows) == 1, "the row was not imported")
    require(
        result.rows[0].description == 'He said "hi"',
        "import kept the escaped quotes: %r" % (result.rows[0].description,),
    )


def check_b2(led):
    """A newline inside a quoted field is data, not a record break."""
    text = 'date,description,amount\n2024-01-01,"first line\nsecond line",10.00\n'

    records = led.parse_csv(text)
    require(
        len(records) == 2,
        "an embedded newline split the record (got %d records)" % len(records),
    )
    require(len(records[1]) == 3, "the embedded newline changed the field count")
    require(
        records[1][1] == "first line\nsecond line",
        "the embedded newline was not preserved: %r" % (records[1][1],),
    )

    result = led.import_statement(text)
    require(len(result.rows) == 1, "the multiline row was not imported")
    require(
        result.rows[0].description == "first line\nsecond line",
        "the imported description lost its newline",
    )


def check_b3(led):
    """A leading byte-order mark is not part of the first header cell."""
    text = "\ufeffdate,description,amount\n2024-01-01,Coffee,3.50\n"

    records = led.parse_csv(text)
    require(
        records[0] == ["date", "description", "amount"],
        "the BOM stayed in the header: %r" % (records[0],),
    )
    result = led.import_statement(text)
    require(len(result.rows) == 1, "the BOM prevented the import")
    require(result.rows[0].description == "Coffee", "the row was imported incorrectly")


def check_b4(led):
    """CRLF is one record separator and leaves no carriage return in fields."""
    text = "date,description,amount\r\n2024-01-01,Coffee,3.50\r\n"

    records = led.parse_csv(text)
    require(
        records == [["date", "description", "amount"], ["2024-01-01", "Coffee", "3.50"]],
        "CRLF was not normalized: %r" % (records,),
    )
    require(
        "\r" not in records[1][1],
        "a carriage return remained in the description field",
    )
    result = led.import_statement(text)
    require(len(result.rows) == 1, "the CRLF statement was not imported")
    require(result.rows[0].description == "Coffee", "the imported field kept the CR")


def check_b5(led):
    """A single comma with one to four trailing digits is a decimal comma."""
    cases = [
        ("12,34", Decimal("12.34")),
        ("1,5", Decimal("1.5")),
        ("1234,56", Decimal("1234.56")),
    ]
    for text, expected in cases:
        actual = led.parse_amount(text)
        require(
            actual == expected,
            "parse_amount(%r) returned %r, expected %r" % (text, actual, expected),
        )
    require(
        led.parse_amount("1,234.50") == Decimal("1234.50"),
        "the grouping-plus-dot form regressed",
    )


def check_b6(led):
    """Parentheses mark a negative amount."""
    cases = [
        ("(1,234.50)", Decimal("-1234.50")),
        ("(500.00)", Decimal("-500.00")),
        ("(0.01)", Decimal("-0.01")),
    ]
    for text, expected in cases:
        actual = led.parse_amount(text)
        require(
            actual == expected,
            "parse_amount(%r) returned %r, expected %r" % (text, actual, expected),
        )
    require(
        led.parse_amount("12.50") == Decimal("12.50"),
        "a plain positive amount changed sign",
    )


def check_b7(led):
    """The duplicate fingerprint includes account and date."""
    text = (
        "date,description,amount,account\n"
        "2024-01-01,Coffee,3.50,A\n"
        "2024-01-02,Coffee,3.50,A\n"
        "2024-01-01,Coffee,3.50,B\n"
        "2024-01-01,Coffee,3.50,A\n"
    )

    result = led.import_statement(text)

    require(
        len(result.rows) == 3,
        "expected three distinct transactions, got %d" % len(result.rows),
    )
    require(
        len(result.rejected) == 1,
        "expected exactly the repeated row to be rejected, got %d rejections"
        % len(result.rejected),
    )
    require(
        result.rejected[0].reason == "duplicate transaction",
        "the rejection reason is %r" % (result.rejected[0].reason,),
    )
    dates = sorted(row.date.isoformat() for row in result.rows)
    require(
        dates == ["2024-01-01", "2024-01-01", "2024-01-02"],
        "the dates of the accepted rows are wrong: %r" % (dates,),
    )
    accounts = sorted(row.account for row in result.rows)
    require(
        accounts == ["A", "A", "B"],
        "the accounts of the accepted rows are wrong: %r" % (accounts,),
    )


def check_b8(led):
    """Slash dates are day-first."""
    require(
        led.parse_date("03/02/2024") == datetime.date(2024, 2, 3),
        "03/02/2024 must be 3 February 2024",
    )
    require(
        led.parse_date("05/11/2024") == datetime.date(2024, 11, 5),
        "05/11/2024 must be 5 November 2024",
    )

    text = "date,description,amount\n03/02/2024,Coffee,3.50\n"
    result = led.import_statement(text)
    require(len(result.rows) == 1, "the day-first row was rejected")
    require(
        result.rows[0].date == datetime.date(2024, 2, 3),
        "the imported date is %r" % (result.rows[0].date,),
    )


def check_b9(led):
    """The first matching rule wins, not the last one."""
    rules = [
        led.Rule("transfer", "Transfers"),
        led.Rule("transfer to savings", "Savings"),
    ]
    require(
        led.categorize("TRANSFER TO SAVINGS", rules) == "Transfers",
        "the first matching rule must win",
    )
    require(
        led.categorize("monthly transfer", rules) == "Transfers",
        "the broad rule did not match",
    )
    require(
        led.categorize("groceries", rules) == "Uncategorized",
        "an unmatched description must be Uncategorized",
    )

    text = "date,description,amount\n2024-01-01,TRANSFER TO SAVINGS,10.00\n"
    result = led.import_statement(text, rules=rules)
    require(len(result.rows) == 1, "the categorized row was not imported")
    require(
        result.rows[0].category == "Transfers",
        "import used the last matching rule: %r" % (result.rows[0].category,),
    )


def check_b10(led):
    """Running balance keeps exact amounts and rounds only for display."""
    text = (
        "date,description,amount\n"
        "2024-01-01,First credit,0.005\n"
        "2024-01-02,Second credit,0.005\n"
    )
    result = led.import_statement(text)
    require(len(result.rows) == 2, "both rows must be accepted")
    require(
        [row.amount for row in result.rows] == [Decimal("0.005"), Decimal("0.005")],
        "the parsed amounts lost precision",
    )

    report = led.build_report(result.rows)

    balances = [item.balance for item in report.rows]
    require(
        balances == [Decimal("0.005"), Decimal("0.010")],
        "the exact running balances are wrong: %r" % (balances,),
    )
    formatted = [item.formatted_balance for item in report.rows]
    require(
        formatted == ["0.01", "0.01"],
        "the formatted balances are wrong: %r" % (formatted,),
    )
    require(
        report.closing_balance == Decimal("0.010"),
        "closing_balance used rounded amounts: %r" % (report.closing_balance,),
    )
    require(
        report.total_credits == Decimal("0.010"),
        "total_credits is wrong: %r" % (report.total_credits,),
    )
    require(
        report.total_debits == Decimal("0"),
        "total_debits is wrong: %r" % (report.total_debits,),
    )


CHECKS = [
    ("B1", check_b1),
    ("B2", check_b2),
    ("B3", check_b3),
    ("B4", check_b4),
    ("B5", check_b5),
    ("B6", check_b6),
    ("B7", check_b7),
    ("B8", check_b8),
    ("B9", check_b9),
    ("B10", check_b10),
]


def shorten_error(exc):
    if isinstance(exc, AssertionError):
        text = str(exc) or "assertion failed"
    else:
        text = "%s: %s" % (type(exc).__name__, exc)
    return " ".join(text.split())[:500]


def run_checks(workdir):
    started = time.time()
    details = []
    try:
        package = load_package(workdir)
        load_error = None
    except Exception as exc:  # noqa: BLE001 - a broken tree grades as all failed
        package = None
        load_error = "%s: %s" % (type(exc).__name__, exc)

    for bug_id, check in CHECKS:
        if package is None:
            details.append({"id": bug_id, "fixed": False, "error": load_error})
            continue
        try:
            check(package)
            details.append({"id": bug_id, "fixed": True, "error": ""})
        except Exception as exc:  # noqa: BLE001 - one failure must not stop the rest
            print("%s failed: %s" % (bug_id, traceback.format_exc()), file=sys.stderr)
            details.append({"id": bug_id, "fixed": False, "error": shorten_error(exc)})

    fixed = sum(1 for detail in details if detail["fixed"])
    total = len(details)
    return {
        "task": TASK_ID,
        "type": "bugfix",
        "total": total,
        "fixed": fixed,
        "fix_rate": (float(fixed) / total) if total else 0.0,
        "details": details,
        "duration_seconds": round(time.time() - started, 3),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description="Grade the bugfix-csv-ledger task")
    parser.add_argument("--workdir", required=True)
    parser.add_argument("--baseline-workdir", default=None)
    parser.add_argument("--measure-baseline", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    if not os.path.isdir(args.workdir):
        print("error: --workdir is not a directory: %s" % args.workdir, file=sys.stderr)
        return 2

    payload = run_checks(args.workdir)
    print(json.dumps(payload, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
