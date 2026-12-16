import os
import sqlite3
import tempfile
import unittest

from salesreport import build_db, build_demo_db, report


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)

    def path(self, name="sales.db"):
        return os.path.join(self.directory.name, name)

    def scalar(self, db_path, sql):
        connection = sqlite3.connect(db_path)
        try:
            return connection.execute(sql).fetchone()[0]
        finally:
            connection.close()

    def test_row_counts(self):
        path = self.path()
        build_db(path, 40, 1)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM regions"), 8)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM products"), 200)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM orders"), 5)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM order_items"), 40)
        self.assertEqual(
            self.scalar(path, "SELECT MIN(quantity) FROM order_items"), 1
        )
        self.assertEqual(
            self.scalar(path, "SELECT MAX(quantity) FROM order_items"), 4
        )

    def test_empty_data_set(self):
        path = self.path()
        build_db(path, 0, 5)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM orders"), 0)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM order_items"), 0)
        summary = report(path, "2024-01-01", "2024-12-31")
        self.assertEqual(summary["order_count"], 0)
        self.assertEqual(summary["line_item_count"], 0)
        self.assertEqual(summary["units"], 0)
        self.assertEqual(summary["revenue_cents"], 0)
        self.assertEqual(summary["by_region"], [])
        self.assertEqual(summary["top_products"], [])

    def test_same_seed_reproduces_the_same_rows(self):
        first = self.path("first.db")
        second = self.path("second.db")
        build_db(first, 64, 9)
        build_db(second, 64, 9)
        query = "SELECT order_id, order_date, region_id FROM orders ORDER BY order_id"
        items = (
            "SELECT order_id, line_no, product_id, quantity, unit_price_cents "
            "FROM order_items ORDER BY order_id, line_no"
        )
        for sql in (query, items):
            connection = sqlite3.connect(first)
            try:
                left = connection.execute(sql).fetchall()
            finally:
                connection.close()
            connection = sqlite3.connect(second)
            try:
                right = connection.execute(sql).fetchall()
            finally:
                connection.close()
            self.assertEqual(left, right)
        start, end = "2024-01-01", "2024-06-28"
        self.assertEqual(report(first, start, end), report(second, start, end))

    def test_rebuild_replaces_previous_data(self):
        path = self.path()
        build_db(path, 8, 2)
        build_db(path, 24, 3)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM orders"), 3)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM order_items"), 24)

    def test_invalid_rows(self):
        path = self.path()
        for rows in (-1, "8", 3.5, True):
            with self.assertRaises(ValueError):
                build_db(path, rows, 1)

    def test_indexes_exist(self):
        path = self.path()
        build_db(path, 8, 1)
        connection = sqlite3.connect(path)
        try:
            orders = {
                row[1]
                for row in connection.execute("PRAGMA index_list('orders')").fetchall()
            }
            items = {
                row[1]
                for row in connection.execute(
                    "PRAGMA index_list('order_items')"
                ).fetchall()
            }
        finally:
            connection.close()
        self.assertIn("idx_orders_date", orders)
        self.assertIn("idx_items_order", items)
        self.assertIn("idx_items_product", items)

    def test_demo_builder_uses_defaults(self):
        path = self.path()
        build_demo_db(path, rows=16, seed=4)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM order_items"), 16)
        self.assertEqual(self.scalar(path, "SELECT COUNT(*) FROM orders"), 2)


if __name__ == "__main__":
    unittest.main()
