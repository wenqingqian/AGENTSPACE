"""The public report entry point."""

from . import aggregate, db
from .dates import validate_range


def report(db_path, start_date, end_date):
    """Aggregate sales for the inclusive date range."""
    validate_range(start_date, end_date)

    connection = db.connect(db_path)
    try:
        region_counts = db.fetch_region_order_counts(
            connection, start_date, end_date
        )
        region_product_rows = db.fetch_region_product_totals(
            connection, start_date, end_date
        )
        region_names = db.fetch_region_names(connection)
        by_region, product_totals = aggregate.combine(
            region_counts, region_product_rows, region_names
        )
        ranked = aggregate.ranked_products(product_totals)
        product_names = db.fetch_product_names(
            connection, [product_id for product_id, _, _ in ranked]
        )
    finally:
        connection.close()

    top_products = [
        {
            "product_id": product_id,
            "name": product_names[product_id],
            "units": units,
            "revenue_cents": revenue,
        }
        for product_id, units, revenue in ranked
    ]

    return {
        "start_date": start_date,
        "end_date": end_date,
        "order_count": sum(row["order_count"] for row in by_region),
        "line_item_count": sum(row["line_item_count"] for row in by_region),
        "units": sum(row["units"] for row in by_region),
        "revenue_cents": sum(row["revenue_cents"] for row in by_region),
        "by_region": by_region,
        "top_products": top_products,
    }
