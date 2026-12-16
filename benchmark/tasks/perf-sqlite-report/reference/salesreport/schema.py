"""Database schema and the fixed catalogue used by the demo data set."""

from datetime import date

REGION_NAMES = (
    "central",
    "east",
    "north",
    "northwest",
    "online",
    "south",
    "southeast",
    "west",
)

PRODUCT_COUNT = 200
ITEMS_PER_ORDER = 8
DATE_START = date(2024, 1, 1)
DATE_SPAN_DAYS = 180

SCHEMA_SQL = """
CREATE TABLE regions (
    region_id  INTEGER PRIMARY KEY,
    name       TEXT NOT NULL UNIQUE
);
CREATE TABLE products (
    product_id INTEGER PRIMARY KEY,
    name       TEXT NOT NULL UNIQUE,
    price_cents INTEGER NOT NULL
);
CREATE TABLE orders (
    order_id   INTEGER PRIMARY KEY,
    order_date TEXT NOT NULL,
    region_id  INTEGER NOT NULL
);
CREATE TABLE order_items (
    order_id         INTEGER NOT NULL,
    line_no          INTEGER NOT NULL,
    product_id       INTEGER NOT NULL,
    quantity         INTEGER NOT NULL,
    unit_price_cents INTEGER NOT NULL,
    PRIMARY KEY (order_id, line_no)
);
"""

INDEX_SQL = """
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_items_order ON order_items(order_id);
CREATE INDEX idx_items_product ON order_items(product_id);
"""


def product_name(product_id):
    return "Product %03d" % product_id


def product_price(product_id):
    return 100 + (product_id * 37) % 9000


def region_rows():
    return list(enumerate(REGION_NAMES, 1))


def product_rows():
    return [
        (product_id, product_name(product_id), product_price(product_id))
        for product_id in range(1, PRODUCT_COUNT + 1)
    ]
