"""Validation of the ISO date strings accepted by the report API."""

from datetime import datetime


def parse_date(text):
    if not isinstance(text, str):
        raise ValueError("date must be a YYYY-MM-DD string")
    try:
        return datetime.strptime(text, "%Y-%m-%d").date()
    except ValueError:
        raise ValueError("invalid date: %r" % (text,)) from None


def validate_range(start_date, end_date):
    start = parse_date(start_date)
    end = parse_date(end_date)
    if start > end:
        raise ValueError("start date must not be after end date")
    return start_date, end_date
