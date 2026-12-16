"""Request objects and query-string parsing."""

import json
from urllib.parse import unquote

__all__ = ["QueryParams", "Request", "parse_query"]


class QueryParams(object):
    """Ordered query parameters that keep repeated names."""

    def __init__(self, pairs):
        self._pairs = list(pairs)
        self._first = {}
        for name, value in self._pairs:
            if name not in self._first:
                self._first[name] = value

    def get(self, name, default=None):
        return self._first.get(name, default)

    def getall(self, name):
        return [value for key, value in self._pairs if key == name]

    def __getitem__(self, name):
        if name not in self._first:
            raise KeyError(name)
        return self._first[name]

    def __contains__(self, name):
        return name in self._first

    def __iter__(self):
        return iter(self._first)

    def items(self):
        return list(self._pairs)

    def __len__(self):
        return len(self._pairs)


def parse_query(query):
    """Parse a raw query string into ordered name/value pairs."""
    if not query:
        return QueryParams([])
    values = {}
    for component in query.split("&"):
        if not component:
            continue
        name, separator, value = component.partition("=")
        name = unquote(name)
        value = unquote(value) if separator else ""
        values[name] = value
    return QueryParams(list(values.items()))


class Request(object):
    """A request handed to route handlers and middleware."""

    def __init__(self, method, path, query, headers=None, body=b"", params=None):
        self.method = method.upper()
        self.path = path
        self.query = query
        self.headers = dict(headers or {})
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.body = bytes(body)
        self.params = dict(params or {})

    def json(self):
        """Decode the request body as JSON."""
        return json.loads(self.body.decode("utf-8"))
