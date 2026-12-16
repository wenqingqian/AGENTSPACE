# webframe

`webframe` is a small in-process web framework for tests, tools, and embedded
HTTP-like routing. It performs no network I/O: `App.handle()` takes a method,
a request target, headers, and a body, and returns a `Response`.

`SPEC.md` is the single source of truth for the behaviour. The package has no
third-party dependencies and supports Python 3.8 and newer.

## Example

```python
from webframe import App, Response

app = App()

@app.get("/hello/<name>")
def hello(request, name):
    return Response(body=("hello " + name).encode())

response = app.handle("GET", "/hello/world?lang=en")
assert response.status == 200
assert response.body == b"hello world"
```

Routes are registered with `app.route`, `app.get`, `app.post`, `app.put`,
`app.patch`, or `app.delete`. Middleware is registered with `app.use` and
exception handlers with `app.errorhandler`.

Requests expose `method`, `path`, `query`, `headers`, `body`, `params`, and a
`json()` helper for JSON bodies. Responses expose `status`, `headers`, and
`body`.

## Tests

```console
$ python3 -m unittest discover -s tests -v
```
