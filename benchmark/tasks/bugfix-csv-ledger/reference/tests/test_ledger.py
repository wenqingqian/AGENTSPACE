"""Visible tests for the ledger package.

They cover the common paths of the specification, not every documented
behavior.
"""

import os
import sys
import unittest
from decimal import Decimal

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from ledger import (  # noqa: E402
    DEFAULT_CATEGORY,
    Rule,
    build_report,
    categorize,
    format_amount,
    import_statement,
    parse_amount,
    parse_csv,
)


class ParserTests(unittest.TestCase):
    def test_parse_basic_records(self):
        records = parse_csv("date,amount\n2024-01-02,10.00\n")

        self.assertEqual(records, [["date", "amount"], ["2024-01-02", "10.00"]])

    def test_quoted_field_may_contain_a_comma(self):
        records = parse_csv('name,note\n"Doe, Jane",hello\n')

        self.assertEqual(records[1], ["Doe, Jane", "hello"])

    def test_byte_order_mark_is_ignored(self):
        records = parse_csv("\ufeffdate,amount\n2024-01-02,10.00\n")

        self.assertEqual(records[0], ["date", "amount"])

    def test_crlf_line_endings(self):
        records = parse_csv("date,amount\r\n2024-01-02,10.00\r\n")

        self.assertEqual(records, [["date", "amount"], ["2024-01-02", "10.00"]])


class AmountTests(unittest.TestCase):
    def test_decimal_point_and_thousands(self):
        self.assertEqual(parse_amount("1,234.50"), Decimal("1234.50"))
        self.assertEqual(parse_amount("0.005"), Decimal("0.005"))
        self.assertEqual(parse_amount("-42.00"), Decimal("-42.00"))

    def test_format_uses_grouping_and_two_decimals(self):
        self.assertEqual(format_amount(Decimal("1234.5")), "1,234.50")
        self.assertEqual(format_amount(Decimal("-9876.5")), "-9,876.50")
        self.assertEqual(format_amount(Decimal("2.345")), "2.35")


class ImportTests(unittest.TestCase):
    TEXT = (
        "date,description,amount,account\n"
        "2024-01-02,Coffee,-3.50,checking\n"
        "2024-01-03,Salary,2500.00,checking\n"
    )

    def test_import_returns_rows_in_order(self):
        result = import_statement(self.TEXT)

        self.assertEqual(len(result.rows), 2)
        self.assertEqual(len(result.rejected), 0)
        first = result.rows[0]
        self.assertEqual(first.date.isoformat(), "2024-01-02")
        self.assertEqual(first.description, "Coffee")
        self.assertEqual(first.amount, Decimal("-3.50"))
        self.assertEqual(first.account, "checking")

    def test_identical_rows_are_rejected_as_duplicates(self):
        text = self.TEXT + "2024-01-02,Coffee,-3.50,checking\n"

        result = import_statement(text)

        self.assertEqual(len(result.rows), 2)
        self.assertEqual(len(result.rejected), 1)
        self.assertEqual(result.rejected[0].reason, "duplicate transaction")

    def test_invalid_and_unsupported_dates_are_rejected(self):
        text = (
            "date,description,amount\n"
            "2024-02-30,Bad day,1.00\n"
            "2024/02/03,Bad format,2.00\n"
            "2024-02-03,Good day,3.00\n"
        )

        result = import_statement(text)

        self.assertEqual(len(result.rows), 1)
        self.assertEqual(result.rows[0].description, "Good day")
        self.assertEqual(len(result.rejected), 2)

    def test_description_is_trimmed(self):
        text = "date,description,amount\n2024-01-02,  Coffee  ,-3.50\n"

        result = import_statement(text)

        self.assertEqual(result.rows[0].description, "Coffee")


class RulesTests(unittest.TestCase):
    def test_rule_matches_case_insensitively(self):
        rules = [Rule("salary", "Income")]

        self.assertEqual(categorize("Monthly SALARY", rules), "Income")
        self.assertEqual(categorize("Groceries", rules), DEFAULT_CATEGORY)


class ReportTests(unittest.TestCase):
    def test_running_balance_and_totals(self):
        text = (
            "date,description,amount\n"
            "2024-01-01,Opening deposit,100.00\n"
            "2024-01-02,Groceries,-25.50\n"
            "2024-01-03,Refund,5.25\n"
        )
        result = import_statement(text)

        report = build_report(result.rows)

        self.assertEqual(
            [item.balance for item in report.rows],
            [Decimal("100.00"), Decimal("74.50"), Decimal("79.75")],
        )
        self.assertEqual(report.closing_balance, Decimal("79.75"))
        self.assertEqual(report.total_credits, Decimal("105.25"))
        self.assertEqual(report.total_debits, Decimal("25.50"))
        self.assertEqual(
            report.render().splitlines()[1], "2024-01-02\tGroceries\t-25.50\t74.50"
        )


if __name__ == "__main__":
    unittest.main()
