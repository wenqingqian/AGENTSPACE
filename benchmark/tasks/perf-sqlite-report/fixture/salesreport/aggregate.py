"""Region and product aggregation for the report."""


def region_totals(orders, region_names, items_by_order):
    rows = []
    for region_id in sorted(region_names):
        order_count = 0
        for order_id, order_region in orders:
            if order_region == region_id:
                order_count += 1
        if order_count == 0:
            continue
        line_item_count = 0
        units = 0
        revenue = 0
        for order_id, order_region in orders:
            if order_region != region_id:
                continue
            for product_id, quantity, price in items_by_order[order_id]:
                line_item_count += 1
                units += quantity
                revenue += quantity * price
        rows.append(
            {
                "region": region_names[region_id],
                "order_count": order_count,
                "line_item_count": line_item_count,
                "units": units,
                "revenue_cents": revenue,
            }
        )
    rows.sort(key=lambda row: row["region"])
    return rows


def top_products(records, product_names):
    totals = {}
    for region_id, product_id, quantity, price in records:
        entry = totals.get(product_id)
        if entry is None:
            entry = [0, 0]
            totals[product_id] = entry
        entry[0] += quantity
        entry[1] += quantity * price

    ranked = sorted(
        totals.items(),
        key=lambda item: (-item[1][1], -item[1][0], item[0]),
    )[:10]
    return [
        {
            "product_id": product_id,
            "name": product_names[product_id],
            "units": values[0],
            "revenue_cents": values[1],
        }
        for product_id, values in ranked
    ]
