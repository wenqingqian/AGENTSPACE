"""Turn raw CSV records into validated statement rows."""

import datetime
import re

from . import money
from .parser import parse_csv
from .rules import DEFAULT_CATEGORY, categorize

REQUIRED_COLUMNS = ("date", "description", "amount")
OPTIONAL_COLUMNS = ("account",)
KNOWN_COLUMNS = REQUIRED_COLUMNS + OPTIONAL_COLUMNS

ISO_DATE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})$")
DAY_FIRST_DATE = re.compile(r"^(\d{2})/(\d{2})/(\d{4})$")


class StatementError(ValueError):
    """The statement as a whole cannot be imported (header or CSV level)."""


class RowError(ValueError):
    """One data row is invalid and is rejected."""


class StatementRow:
    """One accepted transaction."""

    __slots__ = ("account", "date", "description", "amount", "category", "record_index")

    def __init__(
        self, account, date, description, amount, category, record_index
    ):
        self.account = account
        self.date = date
        self.description = description
        self.amount = amount
        self.category = category
        self.record_index = record_index

    def __repr__(self):
        return "StatementRow(%r, %r, %r, %r)" % (
            self.account,
            self.date,
            self.description,
            self.amount,
        )


class RejectedRow:
    """One rejected data record and why it was rejected."""

    __slots__ = ("record_index", "reason")

    def __init__(self, record_index, reason):
        self.record_index = record_index
        self.reason = reason

    def __repr__(self):
        return "RejectedRow(%r, %r)" % (self.record_index, self.reason)


class ImportResult:
    """Accepted rows, rejected records and the normalized header names."""

    __slots__ = ("headers", "rows", "rejected")

    def __init__(self, headers, rows, rejected):
        self.headers = headers
        self.rows = rows
        self.rejected = rejected

    def __repr__(self):
        return "ImportResult(rows=%d, rejected=%d)" % (
            len(self.rows),
            len(self.rejected),
        )


def parse_date(text):
    """Parse an ISO ``YYYY-MM-DD`` or day-first ``DD/MM/YYYY`` date.

    Any other shape, and any calendar-invalid date, raises ``RowError``.
    """
    stripped = text.strip()
    match = ISO_DATE.match(stripped)
    if match:
        year, month, day = (int(part) for part in match.groups())
    else:
        match = DAY_FIRST_DATE.match(stripped)
        if not match:
            raise RowError("unsupported date format: %r" % text)
        day, month, year = (int(part) for part in match.groups())
    try:
        return datetime.date(year, month, day)
    except ValueError:
        raise RowError("invalid calendar date: %r" % text)


def _header_map(raw_header):
    names = []
    for cell in raw_header:
        names.append(cell.strip().lower())
    mapping = {}
    for index, name in enumerate(names):
        if name in KNOWN_COLUMNS:
            if name in mapping:
                raise StatementError("duplicate column: %s" % name)
            mapping[name] = index
    missing = [name for name in REQUIRED_COLUMNS if name not in mapping]
    if missing:
        raise StatementError(
            "missing required column(s): %s" % ", ".join(missing)
        )
    return names, mapping


def _build_row(mapping, raw, header_size, record_index):
    if len(raw) != header_size:
        raise RowError(
            "wrong column count: expected %d, got %d" % (header_size, len(raw))
        )

    def field(name):
        index = mapping.get(name)
        return raw[index] if index is not None else ""

    account = field("account").strip()
    description = field("description").strip()
    row_date = parse_date(field("date"))
    amount = money.parse_amount(field("amount"))
    return StatementRow(
        account=account,
        date=row_date,
        description=description,
        amount=amount,
        category=DEFAULT_CATEGORY,
        record_index=record_index,
    )


def import_statement(text, rules=()):
    """Parse and validate a statement.

    The first record is the header. Required columns are ``date``,
    ``description`` and ``amount``; ``account`` is optional. Header cells are
    stripped and compared case-insensitively; unknown columns are ignored.

    Data records are handled in input order. A record with the wrong column
    count, an unsupported date or an invalid amount is rejected. Two records
    are duplicates when account, date, description and amount are all equal;
    the first is accepted and every later one is rejected with reason
    ``"duplicate transaction"``.
    """
    records = parse_csv(text)
    if not records:
        raise StatementError("empty statement")
    header_names, mapping = _header_map(records[0])

    rule_list = list(rules)
    accepted = []
    rejected = []
    fingerprints = set()
    for record_index, raw in enumerate(records[1:], start=1):
        if len(raw) == 1 and not raw[0].strip():
            continue
        try:
            row = _build_row(mapping, raw, len(header_names), record_index)
        except RowError as exc:
            rejected.append(RejectedRow(record_index, str(exc)))
            continue
        fingerprint = (row.account, row.date, row.description, row.amount)
        if fingerprint in fingerprints:
            rejected.append(RejectedRow(record_index, "duplicate transaction"))
            continue
        fingerprints.add(fingerprint)
        row.category = categorize(row.description, rule_list)
        accepted.append(row)

    return ImportResult(header_names, accepted, rejected)
