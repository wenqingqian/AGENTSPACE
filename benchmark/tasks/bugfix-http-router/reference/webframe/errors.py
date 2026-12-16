"""HTTP error types raised by webframe applications."""

__all__ = [
    "HTTPError",
    "BadRequest",
    "NotFound",
    "MethodNotAllowed",
    "UnsupportedMediaType",
]


class HTTPError(Exception):
    """Base class for errors that map directly to an HTTP response."""

    status = 500
    default_message = "Internal Server Error"

    def __init__(self, message=None, headers=None):
        self.message = self.default_message if message is None else message
        self.headers = dict(headers or {})
        super().__init__(self.message)


class BadRequest(HTTPError):
    status = 400
    default_message = "Bad Request"


class NotFound(HTTPError):
    status = 404
    default_message = "Not Found"


class MethodNotAllowed(HTTPError):
    status = 405
    default_message = "Method Not Allowed"

    def __init__(self, allowed=(), message=None):
        self.allowed = list(allowed)
        headers = {"Allow": ", ".join(self.allowed)} if self.allowed else {}
        super().__init__(message, headers)


class UnsupportedMediaType(HTTPError):
    status = 415
    default_message = "Unsupported Media Type"
