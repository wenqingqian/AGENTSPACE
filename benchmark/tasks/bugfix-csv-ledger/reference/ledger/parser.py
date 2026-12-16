"""RFC 4180 style CSV parsing.

The parser works on text, not files: callers decide how to decode bytes.
Records are lists of strings; every record has the same field count only if
the input is well formed, which normalization checks later.
"""


class ParseError(ValueError):
    """The CSV text cannot be parsed."""


def parse_csv(text):
    """Parse ``text`` into a list of records.

    - a leading byte-order mark is ignored;
    - CRLF, LF and a lone CR are record separators outside quoted fields;
    - commas separate fields outside quoted fields;
    - a field whose first character is ``"`` is quoted: ``""`` inside it is
      one literal quote, and commas and line breaks are data.
    """
    if not isinstance(text, str):
        raise TypeError("parse_csv expects str")
    if text.startswith("\ufeff"):
        text = text[1:]

    records = []
    row = []
    field = []
    in_quotes = False
    index = 0
    length = len(text)
    while index < length:
        char = text[index]
        if char in "\r\n" and not in_quotes:
            if char == "\r" and index + 1 < length and text[index + 1] == "\n":
                index += 1
            row.append("".join(field))
            field = []
            records.append(row)
            row = []
            index += 1
            continue
        if in_quotes:
            if char == '"':
                if index + 1 < length and text[index + 1] == '"':
                    field.append('"')
                    index += 2
                    continue
                in_quotes = False
                index += 1
                continue
            field.append(char)
            index += 1
            continue
        if char == '"' and not field:
            in_quotes = True
            index += 1
            continue
        if char == ",":
            row.append("".join(field))
            field = []
            index += 1
            continue
        field.append(char)
        index += 1

    if in_quotes:
        raise ParseError("unterminated quoted field")
    if field or row:
        row.append("".join(field))
        records.append(row)
    return records
