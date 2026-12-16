import unittest

from webframe import App, Response


class MiddlewareTests(unittest.TestCase):
    def test_single_middleware_wraps_handler(self):
        events = []
        app = App()

        @app.use
        def around(request, call_next):
            events.append("before")
            response = call_next(request)
            events.append("after")
            return response

        @app.get("/ping")
        def ping(request):
            events.append("handler")
            return Response(body=b"pong")

        response = app.handle("GET", "/ping")
        self.assertEqual(response.body, b"pong")
        self.assertEqual(events, ["before", "handler", "after"])

    def test_middleware_can_add_a_header(self):
        app = App()

        @app.use
        def stamp(request, call_next):
            response = call_next(request)
            response.headers["X-Stamp"] = "yes"
            return response

        @app.get("/ping")
        def ping(request):
            return Response(body=b"pong")

        response = app.handle("GET", "/ping")
        self.assertEqual(response.headers.get("x-stamp"), "yes")

    def test_middleware_can_short_circuit(self):
        app = App()
        calls = []

        @app.use
        def block(request, call_next):
            calls.append("middleware")
            return Response(status=418, body=b"blocked")

        @app.get("/ping")
        def ping(request):
            calls.append("handler")
            return Response(body=b"pong")

        response = app.handle("GET", "/ping")
        self.assertEqual(response.status, 418)
        self.assertEqual(response.body, b"blocked")
        self.assertEqual(calls, ["middleware"])

    def test_middleware_runs_for_unmatched_paths_before_dispatch(self):
        events = []
        app = App()

        @app.use
        def observe(request, call_next):
            events.append("before")
            try:
                return call_next(request)
            except Exception:
                events.append("error")
                raise

        response = app.handle("GET", "/missing")
        self.assertEqual(response.status, 404)
        self.assertEqual(events, ["before", "error"])


if __name__ == "__main__":
    unittest.main()
