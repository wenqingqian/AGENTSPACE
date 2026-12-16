"""Running balance and totals for imported statement rows."""

from decimal import Decimal

from . import money


class RowReport:
    """One row together with its exact running balance."""

    __slots__ = ("row", "balance", "formatted_balance")

    def __init__(self, row, balance):
        self.row = row
        self.balance = balance
        self.formatted_balance = money.format_amount(balance)

    def __repr__(self):
        return "RowReport(%r, %r)" % (self.row, self.balance)


class Report:
    """Report rows and totals.

    ``closing_balance`` is ``opening_balance`` plus the exact sum of every
    amount. ``total_credits`` sums positive amounts and ``total_debits`` sums
    the absolute value of negative amounts.
    """

    __slots__ = (
        "rows",
        "opening_balance",
        "closing_balance",
        "total_credits",
        "total_debits",
    )

    def __init__(
        self, rows, opening_balance, closing_balance, total_credits, total_debits
    ):
        self.rows = rows
        self.opening_balance = opening_balance
        self.closing_balance = closing_balance
        self.total_credits = total_credits
        self.total_debits = total_debits

    def render(self):
        """Render tab-separated rows: date, description, amount, balance."""
        lines = []
        for item in self.rows:
            lines.append(
                "%s\t%s\t%s\t%s"
                % (
                    item.row.date.isoformat(),
                    item.row.description,
                    money.format_amount(item.row.amount),
                    item.formatted_balance,
                )
            )
        return "\n".join(lines)


def build_report(rows, opening_balance=Decimal("0")):
    """Build a report with an exact running balance.

    The balance keeps the full precision of the parsed amounts; rounding to
    two decimals happens only in the formatted representation.
    """
    opening = Decimal(opening_balance)
    balance = opening
    total_credits = Decimal("0")
    total_debits = Decimal("0")
    items = []
    for row in rows:
        balance = balance + money.quantize(row.amount)
        if row.amount > 0:
            total_credits += row.amount
        elif row.amount < 0:
            total_debits += -row.amount
        items.append(RowReport(row, balance))
    return Report(items, opening, balance, total_credits, total_debits)
