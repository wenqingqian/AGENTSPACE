"""Region and product aggregation for the report."""


def combine(region_counts, region_product_rows, region_names):
    """Merge SQL aggregate rows into region totals and product totals."""
    regions = {}
    for region_id, order_count in region_counts:
        regions[region_id] = {
            "region": region_names[region_id],
            "order_count": order_count,
            "line_item_count": 0,
            "units": 0,
            "revenue_cents": 0,
        }

    products = {}
    for region_id, product_id, units, revenue, line_item_count in region_product_rows:
        region = regions.get(region_id)
        if region is None:
            region = {
                "region": region_names[region_id],
                "order_count": 0,
                "line_item_count": 0,
                "units": 0,
                "revenue_cents": 0,
            }
            regions[region_id] = region
        region["line_item_count"] += line_item_count
        region["units"] += units
        region["revenue_cents"] += revenue

        product = products.get(product_id)
        if product is None:
            product = [0, 0]
            products[product_id] = product
        product[0] += units
        product[1] += revenue

    by_region = sorted(regions.values(), key=lambda row: row["region"])
    return by_region, products


def ranked_products(product_totals, limit=10):
    ranked = sorted(
        product_totals.items(),
        key=lambda item: (-item[1][1], -item[1][0], item[0]),
    )
    return [
        (product_id, values[0], values[1]) for product_id, values in ranked[:limit]
    ]
