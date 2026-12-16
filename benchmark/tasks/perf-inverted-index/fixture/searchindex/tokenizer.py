"""Text tokenization shared by documents and queries."""

import re

_WORD_RE = re.compile(r"[a-z0-9]+")


def tokenize(text):
    """Return the terms of ``text`` in order.

    Terms are maximal ASCII alphanumeric runs after lowercasing; punctuation,
    underscores and non-ASCII characters separate terms.
    """
    if not isinstance(text, str):
        raise TypeError("text must be a string")
    lowered = text.lower()
    words = []
    for match in _WORD_RE.finditer(lowered):
        words.append(match.group(0))
    return words
