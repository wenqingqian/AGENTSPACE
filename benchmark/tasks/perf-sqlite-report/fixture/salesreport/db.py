"""SQLite access helpers used by the report."""

import sqlite3


def connect(db_path):
    return sqlite3.connect(db_path)


def fetch_orders(db_path, start_date, end_date):
    connection = connect(db_path)
    try:
        return connection.execute(
            "SELECT order_id, region_id FROM orders "
            "WHERE order_date >= ? AND order_date <= ? ORDER BY order_id",
            (start_date, end_date),
        ).fetchall()
    finally:
        connection.close()


def fetch_order_bundle(db_path, order_id):
    connection = connect(db_path)
    try:
        region = connection.execute(
            "SELECT o.region_id, r.name FROM orders o "
            "JOIN regions r ON r.region_id = o.region_id "
            "WHERE o.order_id = ?",
            (order_id,),
        ).fetchone()
        items = connection.execute(
            "SELECT product_id, quantity, unit_price_cents FROM order_items "
            "WHERE order_id = ? ORDER BY line_no",
            (order_id,),
        ).fetchall()
        return region[0], region[1], items
    finally:
        connection.close()


def fetch_product_name(connection, product_id):
    row = connection.execute(
        "SELECT name FROM products WHERE product_id = ?", (product_id,)
    ).fetchone()
    return row[0]
