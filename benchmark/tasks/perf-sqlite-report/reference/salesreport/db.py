"""SQLite access helpers used by the report."""

import sqlite3


def connect(db_path):
    return sqlite3.connect(db_path)


def fetch_region_order_counts(connection, start_date, end_date):
    return connection.execute(
        "SELECT region_id, COUNT(*) FROM orders "
        "WHERE order_date >= ? AND order_date <= ? GROUP BY region_id",
        (start_date, end_date),
    ).fetchall()


def fetch_region_product_totals(connection, start_date, end_date):
    return connection.execute(
        "SELECT o.region_id, oi.product_id, SUM(oi.quantity), "
        "SUM(oi.quantity * oi.unit_price_cents), COUNT(*) "
        "FROM orders o JOIN order_items oi ON oi.order_id = o.order_id "
        "WHERE o.order_date >= ? AND o.order_date <= ? "
        "GROUP BY o.region_id, oi.product_id",
        (start_date, end_date),
    ).fetchall()


def fetch_region_names(connection):
    return dict(connection.execute("SELECT region_id, name FROM regions"))


def fetch_product_names(connection, product_ids):
    if not product_ids:
        return {}
    placeholders = ",".join("?" for _ in product_ids)
    rows = connection.execute(
        "SELECT product_id, name FROM products WHERE product_id IN (%s)"
        % placeholders,
        list(product_ids),
    )
    return dict(rows)
