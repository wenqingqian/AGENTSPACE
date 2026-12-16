# salesreport specification

`salesreport` builds a small SQLite sales database and produces a deterministic
sales report for a closed date range. All money values are integer cents; the
public API never returns floating-point numbers.

## Database schema

`build_db` creates the following tables:

```sql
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
    order_date TEXT NOT NULL,          -- ISO date, YYYY-MM-DD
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
CREATE INDEX idx_orders_date ON orders(order_date);
CREATE INDEX idx_items_order ON order_items(order_id);
CREATE INDEX idx_items_product ON order_items(product_id);
```

`order_items.unit_price_cents` is the price charged for that line; it is not
required to equal the product's current `price_cents`.

## `build_db(path, rows, seed)`

Creates (or replaces) the SQLite database at `path` and fills it with a
deterministic data set.

* `rows` is a non-negative integer: the exact number of `order_items` rows to
  create. A negative or non-integer value raises `ValueError`.
* The number of orders is `ceil(rows / 8)`; every order has eight line items
  except the last order, which has the remainder. `rows = 0` creates no orders
  and no items.
* Eight regions are inserted with ids `1..8` and the names `central`, `east`,
  `north`, `northwest`, `online`, `south`, `southeast`, `west`.
* Two hundred products are inserted with ids `1..200`, names `Product 001` to
  `Product 200`, and prices `100 + (product_id * 37) % 9000` cents.
* Order dates are ISO dates from `2024-01-01` through `2024-06-28` (180
  consecutive days). Every order has a region id in `1..8`.
* Every line item references a product, has a quantity in `1..4`, and stores
  that product's price as `unit_price_cents`.
* All choices are derived from `random.Random(seed)`; building twice with the
  same `rows` and `seed` produces the same rows in the same order.
* An existing file at `path` is replaced, including any stale SQLite journal
  files for it.

`build_demo_db(path, rows=32000, seed=11)` is a convenience wrapper that calls
`build_db` with those defaults.

## `report(db_path, start_date, end_date)`

Reads the database (without modifying it) and returns a report for the inclusive
date range. `start_date` and `end_date` are `YYYY-MM-DD` strings; both boundary
days are included. A malformed date, or a start date later than the end date,
raises `ValueError`.

The return value is a dictionary with exactly these keys:

```python
{
    "start_date": "2024-02-01",
    "end_date": "2024-02-29",
    "order_count": 4,              # orders in range
    "line_item_count": 5,          # order_items rows of those orders
    "units": 8,                    # sum of quantity
    "revenue_cents": 3100,         # sum of quantity * unit_price_cents
    "by_region": [
        {
            "region": "central",   # regions.name
            "order_count": 2,
            "line_item_count": 2,
            "units": 3,
            "revenue_cents": 1300,
        },
        ...
    ],
    "top_products": [
        {
            "product_id": 1,
            "name": "Product 001", # products.name
            "units": 3,
            "revenue_cents": 1500,
        },
        ...
    ],
}
```

Rules:

* `order_count` counts orders whose `order_date` is in the inclusive range,
  including orders that have no line items.
* `line_item_count`, `units` and `revenue_cents` cover exactly the line items
  belonging to those in-range orders (zero-item orders contribute nothing).
* `by_region` has one entry for every region with at least one in-range order,
  even if that region's orders have no line items. Entries are sorted by
  `region` ascending (region names are unique). Its `order_count` counts orders
  in that region; the other fields cover that region's in-range line items.
* `top_products` has at most ten entries and only includes products with at
  least one line item in range. Entries are sorted by `revenue_cents`
  descending, then `units` descending, then `product_id` ascending. `units` is
  the sum of quantities for that product and `revenue_cents` is the sum of
  `quantity * unit_price_cents`.
* An empty range returns zero counts and empty lists.
* All numeric values in the result are Python `int`s. Product and region names
  come from the current rows of their tables.

## Determinism

For a fixed database and date range the report is identical on every call.
