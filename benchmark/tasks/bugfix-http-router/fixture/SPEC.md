# webframe specification

`webframe` is a small in-process web framework. It does not open sockets: an
application receives a method, a request target, headers, and a body, and
returns a response object. This document is the single source of truth for its
behaviour.

The package targets Python 3.8+ and uses the standard library only.

## 1. Public objects

```python
from webframe import (
    App, Request, Response, Headers,
    HTTPError, BadRequest, NotFound, MethodNotAllowed, UnsupportedMediaType,
)
```

- `App` is the application. `App.handle(method, path, headers=None, body=b"")`
  returns a `Response` and never raises for a request-level problem.
- `Request` is the request passed to handlers.
- `Response` is the value returned by handlers and middleware.
- `Headers` is a case-insensitive header mapping.
- The exception classes describe HTTP errors.

## 2. Response

```python
Response(status=200, headers=None, body=b"")
```

- `status` is an integer status code.
- `body` is stored as `bytes`; a `str` body is encoded as UTF-8.
- `headers` is a `Headers` mapping. Header names are case-insensitive for
  lookup, containment, and assignment. The original spelling of a name is kept
  for iteration and is not changed when the same name is assigned again with a
  different case. Values are stored as strings.

`Headers` supports `get(name, default=None)`, `name in headers`,
`headers[name]`, assignment, iteration over the original names, `items()`, and
`len()`. `KeyError` is raised for a missing name.

## 3. Request

A `Request` exposes:

- `method`: the request method, uppercased.
- `path`: the raw path portion of the request target, before `?`, with no
  percent-decoding.
- `query`: a `QueryParams` object (section 4).
- `headers`: a `Headers` mapping. Header lookup is case-insensitive.
- `body`: the request body as `bytes`.
- `params`: a mapping of route parameter names to decoded values (section 6).
- `json()`: the JSON body parser (section 8).

### 4. Query parameters

The query string is everything after the first `?` in the request target. It is
parsed as follows:

- split on `&`; empty components are ignored;
- each component is split at the first `=`; a component without `=` has the
  empty string as its value;
- names and values are percent-decoded with
  `urllib.parse.unquote_plus`, so `+` becomes a space and `%XX` sequences are
  decoded as UTF-8;
- repeated names are kept. Their relative order is preserved.

`QueryParams` provides:

- `get(name, default=None)`: the **first** value for `name`, or `default`;
- `getall(name)`: the list of all values for `name`, in order (empty when the
  name is absent);
- `query[name]`: the first value, raising `KeyError` when absent;
- `name in query`, `items()` (all name/value pairs in order), and `len()` (the
  number of pairs, including duplicates).

## 5. Routing

Register routes on an `App`:

```python
@app.get("/users/<user_id>")
def show_user(request, user_id):
    return Response(body=user_id.encode())
```

- `app.route(pattern, methods=("GET",))` returns a decorator.
- `app.get`, `app.post`, `app.put`, `app.patch`, and `app.delete` are shortcuts
  for one method.
- A pattern must start with `/`. It is split on `/` into segments. A segment is
  either a literal, compared exactly, or a parameter written `<name>` where
  `name` matches `[A-Za-z_][A-Za-z0-9_]*`. Parameter names must be unique in a
  pattern. A malformed pattern raises `ValueError` at registration time.
- Matching is performed on the **raw** request path, split on `/`, before any
  percent-decoding. A parameter matches exactly one non-empty raw segment and
  therefore never spans a `/`. Trailing slashes are significant: `/a` and `/a/`
  are different paths.
- Captured parameter values are percent-decoded with `urllib.parse.unquote`
  (UTF-8; `+` is **not** a space in paths). Because matching happens first, an
  encoded slash `%2F` is part of a single segment and appears as `/` inside the
  decoded parameter value.
- Routes are considered in registration order. The first route that matches
  the path and can serve the method is used. Registering the same pattern and
  method again replaces the earlier handler.
- A handler is called as `handler(request, **params)` and must return a
  `Response`.

### Method handling

- `App.handle` uppercases the method. A route serves a method when the method
  is in its registered methods.
- `HEAD` is special: if no explicitly registered `HEAD` route matches, a
  matching `GET` route is used.
- If at least one route matches the path but none can serve the method, the
  application responds with status 405 and an `Allow` header. `Allow` contains
  the sorted, unique, uppercase method names of all routes whose pattern
  matches the path; `HEAD` is included whenever `GET` is present. Names are
  separated by `", "` (comma and one space). Example: `"GET, HEAD"`.
- If no route matches the path, the application responds with status 404.
- For any request whose method is `HEAD`, the final response keeps its status
  and headers but has an empty body (`b""`). This applies to successful
  responses, middleware-produced responses, and error responses.

Framework-generated error bodies are UTF-8 text with
`Content-Type: text/plain; charset=utf-8`. The default messages are
`Not Found` for 404 and `Method Not Allowed` for 405.

## 6. Route parameters

Only parameter values are decoded, as stated in section 5. Literal route
segments and the request path used for matching are not decoded. For example,
with the route `/files/<name>`:

- `GET /files/report.txt` -> `name == "report.txt"`;
- `GET /files/a%20b` -> `name == "a b"`;
- `GET /files/a%2Fb` -> `name == "a/b"`;
- `GET /files/a/b` -> 404 (two segments after `/files`, while the pattern has
  one).

## 7. Middleware

```python
def timing(request, call_next):
    started = ...
    response = call_next(request)
    ...
    return response

app.use(timing)
```

- `app.use(middleware)` registers a middleware function and returns it, so it
  can also be used as a decorator. A middleware is called as
  `middleware(request, call_next)` and must return a `Response`.
- The **first registered middleware is the outermost one**. During the request
  phase middleware run in registration order; after `call_next` returns, the
  remaining work runs in reverse registration order (onion order).
- Middleware wraps routing as well: it runs for every request, including those
  that end in 404 or 405.
- A middleware may return a response without calling `call_next`, which
  short-circuits the rest of the chain.
- Exceptions raised by a middleware or a handler leave the chain and are
  handled by the application error handling (section 9). A middleware that
  wants to handle an exception itself must catch it around `call_next`.

## 8. JSON bodies

`request.json()` parses the request body:

- The media type is the part of the `Content-Type` header before the first
  `;`, stripped and compared case-insensitively. It must be `application/json`.
  A missing header or another media type raises `UnsupportedMediaType`
  (status 415).
- The body is decoded as UTF-8 and parsed with `json.loads`. Invalid UTF-8,
  invalid JSON, or an empty body raises `BadRequest` (status 400).
- Any JSON value is returned (object, array, string, number, boolean, or
  `null`).
- Header lookup for the content type is case-insensitive.

## 9. Error handling

```python
@app.errorhandler(ZeroDivisionError)
def on_zero(request, exc):
    return Response(status=500, body=b"handled")
```

- `app.errorhandler(exc_type)` registers a handler for an exception class and
  returns it, so it can be used as a decorator. A handler is called as
  `handler(request, exc)`.
- When an exception escapes the middleware chain, the application looks for the
  most specific registered class in `type(exc).__mro__` (exact class first,
  then base classes).
- If a handler is found, its returned `Response` is used **exactly**: its
  status, headers, and body are all preserved.
- If a handler returns something that is not a `Response`, or if the handler
  itself raises, the application responds with status 500 and the body
  `Internal Server Error`.
- If no handler is registered:
  - `HTTPError` instances produce a response with the exception's status, its
    message as the body, and its headers (the 405 `Allow` header included);
  - any other exception produces status 500 and the body
    `Internal Server Error`.
- Framework error responses use `Content-Type: text/plain; charset=utf-8`.

## 10. Application entry point

```python
response = app.handle(method, path, headers=None, body=b"")
```

- `method` is uppercased. `path` may contain a query string after `?`; only the
  first `?` separates the path from the query.
- `headers` is a mapping of header names to values (default: no headers).
- `body` is `bytes`, or `str` which is encoded as UTF-8.
- `handle` always returns a `Response`; it converts HTTP errors and unexpected
  exceptions as described above, and applies the `HEAD` body rule last.

## 11. Example

```python
from webframe import App, Response

app = App()

@app.use
def tag(request, call_next):
    response = call_next(request)
    response.headers["X-Frame"] = "webframe"
    return response

@app.get("/hello/<name>")
def hello(request, name):
    return Response(body=("hello " + name).encode())

response = app.handle("GET", "/hello/world?x=1", headers={}, body=b"")
assert response.status == 200
assert response.body == b"hello world"
assert response.headers["x-frame"] == "webframe"
```
