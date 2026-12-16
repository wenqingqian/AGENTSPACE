"""Route registration, path matching, and method resolution."""

import re
from urllib.parse import unquote

from . import errors

__all__ = ["Route", "Router"]

_PARAMETER = re.compile(r"^<([A-Za-z_][A-Za-z0-9_]*)>$")


class Route(object):
    """One registered pattern and the handler behind it."""

    def __init__(self, pattern, methods, handler):
        if not pattern.startswith("/"):
            raise ValueError("route pattern must start with '/': %r" % (pattern,))
        if isinstance(methods, str):
            methods = (methods,)
        self.pattern = pattern
        self.methods = set(method.upper() for method in methods)
        self.handler = handler
        self.param_names = []

        parts = []
        for segment in pattern.split("/"):
            if segment.startswith("<") or segment.endswith(">"):
                match = _PARAMETER.match(segment)
                if match is None:
                    raise ValueError("invalid route segment %r" % (segment,))
                name = match.group(1)
                if name in self.param_names:
                    raise ValueError("duplicate route parameter %r" % (name,))
                self.param_names.append(name)
                parts.append("([^/]+)")
            else:
                parts.append(re.escape(segment))
        self.regex = re.compile("^" + "/".join(parts) + "$")

    def match(self, path):
        match = self.regex.match(path)
        if match is None:
            return None
        return {name: unquote(value) for name, value in zip(self.param_names, match.groups())}


class Router(object):
    """The ordered collection of routes of an application."""

    def __init__(self):
        self.routes = []

    def add(self, pattern, methods, handler):
        route = Route(pattern, methods, handler)
        for existing in list(self.routes):
            if existing.pattern == pattern and existing.methods & route.methods:
                existing.methods -= route.methods
                if not existing.methods:
                    self.routes.remove(existing)
        self.routes.append(route)
        return handler

    def resolve(self, path, method):
        matches = []
        for route in self.routes:
            params = route.match(path)
            if params is not None:
                matches.append((route, params))
        if not matches:
            raise errors.NotFound()

        for route, params in matches:
            if method in route.methods:
                return route, params
        if method == "HEAD":
            for route, params in matches:
                if "GET" in route.methods:
                    return route, params

        allowed = set()
        for route, _ in matches:
            allowed.update(route.methods)
        if "GET" in allowed:
            allowed.add("HEAD")
        raise errors.MethodNotAllowed(sorted(allowed))
