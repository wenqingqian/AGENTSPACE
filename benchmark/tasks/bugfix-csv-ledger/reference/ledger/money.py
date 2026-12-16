"""Amount parsing and currency formatting.

Amounts are ``decimal.Decimal`` values throughout the package. Parsing keeps
the precision present in the input; formatting rounds half up to two decimals.
"""

from decimal import Decimal, ROUND_HALF_UP

CENT = Decimal("0.01")


class AmountError(ValueError):
    """The text is not a supported amount."""


def parse_amount(text):
    """Parse one amount.

    Accepted forms:

    - plain digits: ``1234``;
    - a decimal point or comma with 1 to 4 fractional digits:
      ``1234.50``, ``12,34``;
    - thousands separators when the separator is repeated or combined with a
      different decimal separator: ``1,234,567``, ``1.234,50``, ``1,234.50``;
    - a leading ``+``/``-`` sign and/or surrounding parentheses for a
      negative value: ``-12.50``, ``(12.50)``.

    When both ``.`` and ``,`` appear, the rightmost one is the decimal
    separator and the other is grouping.
    """
    if not isinstance(text, str):
        raise TypeError("amount must be a string")
    cleaned = text.strip()
    if not cleaned:
        raise AmountError("empty amount")

    negative = False
    if cleaned.startswith("(") and cleaned.endswith(")"):
        negative = True
        cleaned = cleaned[1:-1].strip()
    if cleaned.startswith(("+", "-")):
        if cleaned[0] == "-":
            negative = not negative
        cleaned = cleaned[1:].strip()
    if not cleaned:
        raise AmountError("amount has no digits")
    if any(char not in "0123456789.," for char in cleaned):
        raise AmountError("invalid character in amount: %r" % text)

    dot = cleaned.rfind(".")
    comma = cleaned.rfind(",")
    if dot != -1 and comma != -1:
        if dot > comma:
            integer, fraction = cleaned.rsplit(".", 1)
            integer = integer.replace(",", "")
        else:
            integer, fraction = cleaned.rsplit(",", 1)
            integer = integer.replace(".", "")
        if "." in fraction or "," in fraction:
            raise AmountError("invalid amount: %r" % text)
    elif comma != -1:
        if cleaned.count(",") == 1 and 1 <= len(cleaned) - comma - 1 <= 4:
            integer, fraction = cleaned.rsplit(",", 1)
        else:
            integer, fraction = cleaned.replace(",", ""), ""
    elif dot != -1:
        if cleaned.count(".") == 1 and 1 <= len(cleaned) - dot - 1 <= 4:
            integer, fraction = cleaned.rsplit(".", 1)
        else:
            integer, fraction = cleaned.replace(".", ""), ""
    else:
        integer, fraction = cleaned, ""

    if integer and not integer.isdigit():
        raise AmountError("invalid integer part: %r" % text)
    if fraction and not fraction.isdigit():
        raise AmountError("invalid fractional part: %r" % text)
    if not integer and not fraction:
        raise AmountError("amount has no digits")

    literal = (integer or "0") + ("." + fraction if fraction else "")
    value = Decimal(literal)
    if negative:
        value = -value
    return value


def quantize(value):
    """Round to two decimal places using half-up, the currency convention."""
    if not isinstance(value, Decimal):
        value = Decimal(value)
    return value.quantize(CENT, rounding=ROUND_HALF_UP)


def format_amount(value, *, grouping=True):
    """Format ``value`` as ``-1,234.50``.

    Rounding is half-up to two decimals. Negative values use a leading minus
    sign; a value that rounds to zero is rendered without a sign.
    """
    amount = quantize(value)
    negative = amount < 0
    if negative:
        amount = -amount
    text = format(amount, "f")
    integer, _, fraction = text.partition(".")
    if grouping:
        groups = []
        while len(integer) > 3:
            groups.insert(0, integer[-3:])
            integer = integer[:-3]
        groups.insert(0, integer)
        integer = ",".join(groups)
    return "%s%s.%s" % ("-" if negative else "", integer, fraction)
