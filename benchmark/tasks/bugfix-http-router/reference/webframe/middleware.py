"""Middleware chain construction."""

__all__ = ["build_chain"]


def build_chain(middleware, terminal):
    """Wrap ``terminal`` in the registered middleware functions."""
    handler = terminal
    for item in reversed(middleware):
        previous = handler

        def wrapped(request, item=item, previous=previous):
            return item(request, previous)

        handler = wrapped
    return handler
