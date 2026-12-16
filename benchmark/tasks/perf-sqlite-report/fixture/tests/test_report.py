import os
import sqlite3
import tempfile
import unittest

from salesreport import build_db, report


def make_tiny_database(path):
    build_db(path, 0, 3)
    connection = sqlite3.connect(path)
    try:
        connection.executemany(
            "INSERT INTO orders (order_id, order_date, region_id) VALUES (?, ?, ?)",
            [
                (1, "2024-02-01", 1),
                (2, "2024-02-02", 2),
                (3, "2024-02-03", 1),
                (4, "2024-03-01", 1),
                (5, "2024-02-29", 3),
            ],
        )
        connection.executemany(
            "INSERT INTO order_items "
            "(order_id, line_no, product_id, quantity, unit_price_cents) "
            "VALUES (?, ?, ?, ?, ?)",
            [
                (1, 1, 1, 2, 500),
                (1, 2, 2, 1, 300),
                (2, 1, 3, 1, 1000),
                (2, 2, 1, 1, 500),
                (4, 1, 1, 9, 500),
                (5, 1, 4, 3, 100),
            ],
        )
        connection.commit()
    finally:
        connection.close()


class ReportTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = os.path.join(self.directory.name, "tiny.db")
        make_tiny_database(self.path)

    def test_full_report(self):
        summary = report(self.path, "2024-02-01", "2024-02-29")
        self.assertEqual(
            summary,
            {
                "start_date": "2024-02-01",
                "end_date": "2024-02-29",
                "order_count": 4,
                "line_item_count": 5,
                "units": 8,
                "revenue_cents": 3100,
                "by_region": [
                    {
                        "region": "central",
                        "order_count": 2,
                        "line_item_count": 2,
                        "units": 3,
                        "revenue_cents": 1300,
                    },
                    {
                        "region": "east",
                        "order_count": 1,
                        "line_item_count": 2,
                        "units": 2,
                        "revenue_cents": 1500,
                    },
                    {
                        "region": "north",
                        "order_count": 1,
                        "line_item_count": 1,
                        "units": 3,
                        "revenue_cents": 300,
                    },
                ],
                "top_products": [
                    {
                        "product_id": 1,
                        "name": "Product 001",
                        "units": 3,
                        "revenue_cents": 1500,
                    },
                    {
                        "product_id": 3,
                        "name": "Product 003",
                        "units": 1,
                        "revenue_cents": 1000,
                    },
                    {
                        "product_id": 4,
                        "name": "Product 004",
                        "units": 3,
                        "revenue_cents": 300,
                    },
                    {
                        "product_id": 2,
                        "name": "Product 002",
                        "units": 1,
                        "revenue_cents": 300,
                    },
                ],
            },
        )

    def test_range_boundaries_are_inclusive(self):
        first_day = report(self.path, "2024-02-01", "2024-02-01")
        self.assertEqual(first_day["order_count"], 1)
        self.assertEqual(first_day["line_item_count"], 2)
        self.assertEqual(first_day["revenue_cents"], 1300)
        self.assertEqual([row["region"] for row in first_day["by_region"]], ["central"])

        last_day = report(self.path, "2024-02-29", "2024-02-29")
        self.assertEqual(last_day["order_count"], 1)
        self.assertEqual(last_day["line_item_count"], 1)
        self.assertEqual(last_day["revenue_cents"], 300)

    def test_empty_range(self):
        summary = report(self.path, "2023-01-01", "2023-12-31")
        self.assertEqual(summary["order_count"], 0)
        self.assertEqual(summary["line_item_count"], 0)
        self.assertEqual(summary["units"], 0)
        self.assertEqual(summary["revenue_cents"], 0)
        self.assertEqual(summary["by_region"], [])
        self.assertEqual(summary["top_products"], [])

    def test_zero_item_order_is_counted(self):
        summary = report(self.path, "2024-02-03", "2024-02-03")
        self.assertEqual(summary["order_count"], 1)
        self.assertEqual(summary["line_item_count"], 0)
        self.assertEqual(
            summary["by_region"],
            [
                {
                    "region": "central",
                    "order_count": 1,
                    "line_item_count": 0,
                    "units": 0,
                    "revenue_cents": 0,
                }
            ],
        )
        self.assertEqual(summary["top_products"], [])

    def test_invalid_dates(self):
        for start, end in (
            ("not-a-date", "2024-02-01"),
            ("2024-02-01", "2024-13-01"),
            ("2024-02-02", "2024-02-01"),
        ):
            with self.assertRaises(ValueError):
                report(self.path, start, end)

    def test_top_products_are_limited_and_ordered(self):
        path = os.path.join(self.directory.name, "larger.db")
        build_db(path, 240, 6)
        summary = report(path, "2024-01-01", "2024-06-28")
        top = summary["top_products"]
        self.assertEqual(len(top), 10)
        keys = [
            (-row["revenue_cents"], -row["units"], row["product_id"]) for row in top
        ]
        self.assertEqual(keys, sorted(keys))
        self.assertEqual(summary["order_count"], 30)
        self.assertEqual(summary["line_item_count"], 240)

    def test_result_numeric_fields_are_integers(self):
        summary = report(self.path, "2024-02-01", "2024-02-29")
        for key in ("order_count", "line_item_count", "units", "revenue_cents"):
            self.assertIs(type(summary[key]), int)
        for row in summary["by_region"]:
            for key in ("order_count", "line_item_count", "units", "revenue_cents"):
                self.assertIs(type(row[key]), int)
        for row in summary["top_products"]:
            for key in ("product_id", "units", "revenue_cents"):
                self.assertIs(type(row[key]), int)


if __name__ == "__main__":
    unittest.main()
