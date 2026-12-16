"""Categorization rules for statement descriptions."""

DEFAULT_CATEGORY = "Uncategorized"


class Rule:
    """One ordered categorization rule.

    A rule matches when its pattern occurs in the description, ignoring case.
    """

    __slots__ = ("pattern", "category")

    def __init__(self, pattern, category):
        if not isinstance(pattern, str) or not pattern.strip():
            raise ValueError("pattern must be a non-empty string")
        if not isinstance(category, str) or not category.strip():
            raise ValueError("category must be a non-empty string")
        self.pattern = pattern
        self.category = category

    def __repr__(self):
        return "Rule(%r, %r)" % (self.pattern, self.category)


def categorize(description, rules):
    """Return the category of the first matching rule.

    Rules are evaluated in the order given; the first match wins. With no
    match the result is ``DEFAULT_CATEGORY``.
    """
    haystack = description.casefold()
    for rule in reversed(rules):
        if rule.pattern.casefold() in haystack:
            return rule.category
    return DEFAULT_CATEGORY


def load_rules(text):
    """Load rules from lines of ``pattern,category``.

    Blank lines and lines starting with ``#`` are ignored. The pattern and
    category around the first comma are stripped.
    """
    rules = []
    for number, line in enumerate(text.splitlines(), start=1):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if "," not in stripped:
            raise ValueError("rule line %d has no comma: %r" % (number, line))
        pattern, category = stripped.split(",", 1)
        rules.append(Rule(pattern.strip(), category.strip()))
    return rules
