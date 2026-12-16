# ledger specification

`ledger` imports a bank statement from CSV text and produces a categorized
transaction list and a running-balance report. It uses only the Python
standard library (Python 3.8+) and never touches the network, the locale or
the wall clock.

This document is the source of truth for behavior. The visible tests cover
only part of it.

## Public API

`ledger` exports the following names from its package root:

- `parse_csv(text) -> list[list[str]]`
- `ParseError`
- `parse_amount(text) -> Decimal`, `AmountError`
- `quantize(value) -> Decimal`, `format_amount(value) -> str`
- `parse_date(text) -> datetime.date`
- `import_statement(text, rules=()) -> ImportResult`
- `StatementError`, `RowError`, `StatementRow`, `RejectedRow`, `ImportResult`
- `Rule`, `categorize(description, rules)`, `load_rules(text)`,
  `DEFAULT_CATEGORY`
- `build_report(rows, opening_balance=Decimal("0")) -> Report`,
  `Report`, `RowReport`

The same objects are importable from their defining modules (`ledger.money`,
`ledger.parser`, `ledger.normalize`, `ledger.rules`, `ledger.report`).

## CSV parsing

`parse_csv` implements the RFC 4180 quoting rules used by bank exports:

1. If the text starts with U+FEFF, that byte-order mark is not data and is
   removed.
2. Records are separated by CRLF (`\r\n`), LF (`\n`) or a lone CR (`\r`) when
   they occur outside a quoted field. A CRLF pair produces exactly one record
   boundary and leaves no `\r` in any field.
3. Commas separate fields outside quoted fields.
4. A field whose first character is `"` is quoted. Inside it:
   - a doubled quote `""` is one literal `"` character;
   - commas are data;
   - CR/LF characters are data and do not end the record;
   - a single quote ends the quoted section.
5. A `"` that is not the first character of a field is an ordinary character.
6. An unterminated quoted field raises `ParseError`.
7. A trailing record separator does not create an extra empty record.

`parse_csv` returns every record, including the header. Missing trailing
fields are returned as empty strings (for example `a,` is `["a", ""]`).

## Amounts

`parse_amount(text)` returns a `Decimal` and raises `AmountError` (a
`ValueError`) for malformed input. The algorithm is:

1. Strip surrounding whitespace. Empty text is invalid.
2. If the value is wrapped in parentheses, it is negative and the parentheses
   are removed.
3. A leading `+` or `-` is accepted after that step; `-` toggles the sign.
4. Only digits, `.` and `,` may remain; anything else is invalid.
5. Separator handling:
   - if both `.` and `,` occur, the **rightmost** one is the decimal
     separator and every occurrence of the other is grouping. Example:
     `1,234.50` -> `1234.50`; `1.234,50` -> `1234.50`.
   - if only commas occur: a single comma with 1 to 4 digits after it is a
     decimal comma (`12,34` -> `12.34`, `1,5` -> `1.5`); otherwise commas are
     grouping separators and there is no fractional part (`1,234,567` ->
     `1234567`).
   - if only dots occur: a single dot with 1 to 4 digits after it is a decimal
     point (`1234.5` -> `1234.5`); otherwise dots are grouping separators and
     there is no fractional part (`1.234.567` -> `1234567`).
   - without a separator the value is an integer.
6. Parsing preserves the given fractional precision; it does not round.

The sign is applied after the magnitude is parsed. `(1,234.50)` is
`Decimal("-1234.50")`.

`quantize(value)` rounds to two decimal places with
`decimal.ROUND_HALF_UP`: `2.345` -> `2.35`, `-2.345` -> `-2.35`,
`2.344` -> `2.34`.

`format_amount(value)` quantizes half-up to two decimals and renders
`-1,234.50`: a leading `-` for negative values, commas every three digits in
the integer part, and always exactly two fractional digits. Zero is rendered
`0.00` with no sign.

## Dates

`parse_date(text)` accepts exactly two shapes after stripping whitespace:

- ISO: `YYYY-MM-DD` (four-digit year, two-digit month, two-digit day).
- Day-first: `DD/MM/YYYY` (two-digit day, two-digit month, four-digit year).
  The first number is the day, the second the month.

The date must exist on the calendar (`2024-02-30` and `31/02/2024` are
invalid). Anything else, including `YYYY/MM/DD` and `MM/DD/YYYY`, raises
`RowError`.

## Import

`import_statement(text, rules=())` parses the CSV text and returns an
`ImportResult` with:

- `headers`: the normalized header cells, in input order;
- `rows`: the accepted `StatementRow` objects, in input order;
- `rejected`: `RejectedRow` objects for refused data records.

The first record is the header. Header cells are stripped and lower-cased
before use. `date`, `description` and `amount` are required; `account` is
optional. Unknown columns are ignored. A missing required column or a
duplicated recognized column raises `StatementError`. An empty document or a
document whose header lacks the required columns also raises
`StatementError`.

Data records are numbered from 1 in input order (the header is not counted);
this number is `record_index`. A record that consists of one empty/whitespace
field is blank and skipped. For every other record:

1. It must have exactly as many fields as the header; otherwise it is
   rejected with reason `"wrong column count: expected N, got M"`.
2. `account` is stripped; when the column is absent it is the empty string.
3. `description` is stripped of surrounding whitespace; internal whitespace is
   preserved.
4. `date` must parse with `parse_date`.
5. `amount` must parse with `parse_amount`.
6. The fingerprint `(account, date, description, amount)` is compared with
   previously accepted rows. Amounts compare numerically as `Decimal`
   (`10.0` equals `10.00`). The first occurrence wins; each later occurrence
   is rejected with reason `"duplicate transaction"`. Duplicate detection
   includes every component of the fingerprint: rows that share description
   and amount but differ in account or date are distinct.
7. The row's `category` is `categorize(description, rules)`.

Row-level failures are collected in `rejected`; they do not abort the import.
Only CSV/header-level problems raise.

`StatementRow` exposes `account`, `date`, `description`, `amount`, `category`
and `record_index`. `RejectedRow` exposes `record_index` and `reason`.

## Rules

`Rule(pattern, category)` requires two non-empty strings. Matching is a
case-insensitive substring test: the rule matches when `pattern.casefold()` is
contained in `description.casefold()`.

`categorize(description, rules)` evaluates the rules **in the order given**
and returns the category of the **first** matching rule. When no rule matches
it returns `DEFAULT_CATEGORY`, which is the string `"Uncategorized"`.

`load_rules(text)` reads lines of `pattern,category`; blank lines and lines
starting with `#` are skipped, and the pattern and category around the first
comma are stripped. A non-comment line without a comma raises `ValueError`.

## Report

`build_report(rows, opening_balance=Decimal("0"))` walks the accepted rows in
order and produces a `Report`.

The running balance starts at `opening_balance` and accumulates the **exact**
parsed amounts, with no intermediate rounding. `RowReport.balance` is that
exact cumulative `Decimal`; `RowReport.formatted_balance` is
`format_amount(balance)`.

- `Report.opening_balance` is the exact opening value.
- `Report.closing_balance` is the exact running balance after the last row:
  `opening_balance + sum(row.amount for row in rows)`.
- `Report.total_credits` is the exact sum of the positive amounts.
- `Report.total_debits` is the exact sum of the absolute values of the
  negative amounts.
- `Report.rows` contains one `RowReport` per input row, in order.

`Report.render()` returns one tab-separated line per row:
`<iso-date>\t<description>\t<amount>\t<balance>`, where amount and balance use
`format_amount`.

## Determinism

Parsing, categorization and reporting are pure functions of their arguments.
Nothing depends on the process locale, the system clock, filesystem order or
hash ordering.
