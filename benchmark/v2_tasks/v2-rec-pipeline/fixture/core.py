"""Row pipeline helpers."""
import datetime
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP



def dedupe_rows(rows):
    return list(rows)


def to_iso_date(s):
    return s


def parse_cents(amount):
    return 0


def split_valid(records):
    return [r['id'] for r in records], []


def summary_line(total_cents, count):
    return ''
