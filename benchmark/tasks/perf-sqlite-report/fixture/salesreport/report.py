"""The public report entry point."""

from . import aggregate, db
from .dates import validate_range


def report(db_path, start_date, end_date):
    """Aggregate sales for the inclusive date range."""
    validate_range(start_date, end_date)
    orders = db.fetch_orders(db_path, start_date, end_date)

    items_by_order = {}
    region_names = {}
    records = []
    for order_id, region_id in orders:
        fetched_region, region_name, items = db.fetch_order_bundle(db_path, order_id)
        region_names[fetched_region] = region_name
        items_by_order[order_id] = items
        for product_id, quantity, price in items:
            records.append((fetched_region, product_id, quantity, price))

    product_names = {}
    connection = db.connect(db_path)
    try:
        for region_id, product_id, quantity, price in records:
            product_names[product_id] = db.fetch_product_name(connection, product_id)
    finally:
        connection.close()

    by_region = aggregate.region_totals(orders, region_names, items_by_order)
    top_products = aggregate.top_products(records, product_names)

    return {
        "start_date": start_date,
        "end_date": end_date,
        "order_count": len(orders),
        "line_item_count": len(records),
        "units": sum(record[2] for record in records),
        "revenue_cents": sum(record[2] * record[3] for record in records),
        "by_region": by_region,
        "top_products": top_products,
    }
