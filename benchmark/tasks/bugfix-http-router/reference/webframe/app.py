"""The application object tying routing, middleware, and errors together."""

from . import middleware, router
from . import errors
from .request import Request, parse_query
from .response import Response

__all__ = ["App"]


class App(object):
    """An in-process web application."""

    def __init__(self):
        self.router = router.Router()
        self._middleware = []
        self._error_handlers = {}

    def route(self, pattern, methods=("GET",)):
        def decorator(handler):
            self.router.add(pattern, methods, handler)
            return handler

        return decorator

    def get(self, pattern):
        return self.route(pattern, ("GET",))

    def post(self, pattern):
        return self.route(pattern, ("POST",))

    def put(self, pattern):
        return self.route(pattern, ("PUT",))

    def patch(self, pattern):
        return self.route(pattern, ("PATCH",))

    def delete(self, pattern):
        return self.route(pattern, ("DELETE",))

    def use(self, func):
        self._middleware.append(func)
        return func

    def errorhandler(self, exc_type):
        def decorator(handler):
            self._error_handlers[exc_type] = handler
            return handler

        return decorator

    def handle(self, method, path, headers=None, body=b""):
        method = method.upper()
        if "?" in path:
            raw_path, query_string = path.split("?", 1)
        else:
            raw_path, query_string = path, ""
        request = Request(
            method,
            raw_path,
            parse_query(query_string),
            headers=headers,
            body=body,
        )
        try:
            response = self._run(request)
        except Exception as exc:  # noqa: BLE001 - converted by _error_response
            response = self._error_response(request, exc)
        if not isinstance(response, Response):
            response = self._internal_error()
        if method == "HEAD":
            response = Response(
                status=response.status, headers=response.headers, body=b""
            )
        return response

    def _run(self, request):
        chain = middleware.build_chain(self._middleware, self._dispatch)
        return chain(request)

    def _dispatch(self, request):
        route, params = self.router.resolve(request.path, request.method)
        request.params = params
        return route.handler(request, **params)

    def _error_response(self, request, exc):
        handler = self._find_handler(type(exc))
        if handler is not None:
            try:
                result = handler(request, exc)
            except Exception:  # noqa: BLE001 - handler failures become 500
                return self._internal_error()
            if not isinstance(result, Response):
                return self._internal_error()
            return result

        if isinstance(exc, errors.HTTPError):
            headers = {"Content-Type": "text/plain; charset=utf-8"}
            headers.update(exc.headers)
            return Response(status=exc.status, headers=headers, body=exc.message)
        return self._internal_error()

    def _find_handler(self, exc_type):
        for cls in exc_type.__mro__:
            handler = self._error_handlers.get(cls)
            if handler is not None:
                return handler
        return None

    def _internal_error(self):
        return Response(
            status=500,
            headers={"Content-Type": "text/plain; charset=utf-8"},
            body=b"Internal Server Error",
        )
