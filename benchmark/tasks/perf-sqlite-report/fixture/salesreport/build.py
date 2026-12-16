"""Deterministic construction of the demo sales database."""

import os
import random
import sqlite3
from datetime import timedelta

from .schema import (
    DATE_SPAN_DAYS,
    DATE_START,
    ITEMS_PER_ORDER,
    INDEX_SQL,
    PRODUCT_COUNT,
    REGION_NAMES,
    SCHEMA_SQL,
    product_price,
    product_rows,
    region_rows,
)

_SIDECARS = ("", "-journal", "-wal", "-shm")


def _remove_database(path):
    for suffix in _SIDECARS:
        try:
            os.remove(path + suffix)
        except FileNotFoundError:
            pass


def build_db(path, rows, seed):
    """Create a database at ``path`` with exactly ``rows`` line items."""
    if isinstance(rows, bool) or not isinstance(rows, int):
        raise ValueError("rows must be an integer")
    if rows < 0:
        raise ValueError("rows must be non-negative")

    random_source = random.Random(seed)
    prices = [product_price(product_id) for product_id in range(1, PRODUCT_COUNT + 1)]

    orders = []
    items = []
    order_id = 1
    remaining = rows
    while remaining > 0:
        line_count = min(ITEMS_PER_ORDER, remaining)
        day_offset = random_source.randrange(DATE_SPAN_DAYS)
        order_date = (DATE_START + timedelta(days=day_offset)).isoformat()
        region_id = random_source.randrange(1, len(REGION_NAMES) + 1)
        orders.append((order_id, order_date, region_id))
        for line_no in range(1, line_count + 1):
            product_id = random_source.randrange(1, PRODUCT_COUNT + 1)
            quantity = random_source.randrange(1, 5)
            items.append(
                (
                    order_id,
                    line_no,
                    product_id,
                    quantity,
                    prices[product_id - 1],
                )
            )
        remaining -= line_count
        order_id += 1

    _remove_database(path)
    connection = sqlite3.connect(path)
    try:
        connection.executescript(SCHEMA_SQL)
        connection.executemany(
            "INSERT INTO regions (region_id, name) VALUES (?, ?)", region_rows()
        )
        connection.executemany(
            "INSERT INTO products (product_id, name, price_cents) VALUES (?, ?, ?)",
            product_rows(),
        )
        connection.executemany(
            "INSERT INTO orders (order_id, order_date, region_id) VALUES (?, ?, ?)",
            orders,
        )
        connection.executemany(
            "INSERT INTO order_items "
            "(order_id, line_no, product_id, quantity, unit_price_cents) "
            "VALUES (?, ?, ?, ?, ?)",
            items,
        )
        connection.executescript(INDEX_SQL)
        connection.commit()
    finally:
        connection.close()


def build_demo_db(path, rows=32000, seed=11):
    """Create a convenience data set for examples and manual runs."""
    build_db(path, rows, seed)
