"""Response and case-insensitive header objects."""

__all__ = ["Headers", "Response"]


class Headers(object):
    """A small case-insensitive mapping of header names to string values."""

    def __init__(self, initial=None):
        self._entries = {}
        if initial is None:
            return
        if isinstance(initial, Headers):
            for name, value in initial.items():
                self[name] = value
            return
        for name, value in initial.items():
            self[name] = value

    def __setitem__(self, name, value):
        key = name.lower()
        if key in self._entries:
            self._entries[key] = (self._entries[key][0], str(value))
        else:
            self._entries[key] = (name, str(value))

    def __getitem__(self, name):
        try:
            return self._entries[name.lower()][1]
        except KeyError:
            raise KeyError(name)

    def __contains__(self, name):
        return isinstance(name, str) and name.lower() in self._entries

    def __iter__(self):
        for original, _ in self._entries.values():
            yield original

    def __len__(self):
        return len(self._entries)

    def get(self, name, default=None):
        try:
            return self._entries[name.lower()][1]
        except KeyError:
            return default

    def items(self):
        return [(original, value) for original, value in self._entries.values()]

    def keys(self):
        return [original for original, _ in self._entries.values()]

    def values(self):
        return [value for _, value in self._entries.values()]


class Response(object):
    """An HTTP-like response produced by a handler or middleware."""

    def __init__(self, status=200, headers=None, body=b""):
        self.status = int(status)
        if isinstance(headers, Headers):
            self.headers = headers
        else:
            self.headers = Headers(headers)
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.body = bytes(body)
