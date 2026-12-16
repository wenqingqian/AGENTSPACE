import unittest

from webframe import App, BadRequest, Response


def make_app():
    app = App()

    @app.get("/hello")
    def hello(request):
        return Response(body=b"hello")

    @app.get("/users/<user_id>")
    def user(request, user_id):
        return Response(body=user_id.encode())

    @app.get("/pairs/<left>/<right>")
    def pair(request, left, right):
        return Response(body=(left + ":" + right).encode())

    @app.get("/formats/<name>")
    def file(request, name):
        return Response(body=name.encode())

    return app


class AppTests(unittest.TestCase):
    def test_get_route_returns_body(self):
        response = make_app().handle("GET", "/hello")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.body, b"hello")

    def test_unknown_path_is_404(self):
        response = make_app().handle("GET", "/missing")
        self.assertEqual(response.status, 404)
        self.assertEqual(response.body, b"Not Found")

    def test_wrong_method_is_405(self):
        response = make_app().handle("POST", "/hello")
        self.assertEqual(response.status, 405)
        self.assertEqual(response.headers.get("Allow"), "GET, HEAD")

    def test_parameter_route(self):
        response = make_app().handle("GET", "/users/42")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.body, b"42")

    def test_multiple_parameters(self):
        response = make_app().handle("GET", "/pairs/one/two")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.body, b"one:two")

    def test_route_with_several_methods(self):
        app = App()

        @app.route("/thing", methods=("GET", "POST"))
        def thing(request):
            return Response(body=b"thing")

        self.assertEqual(app.handle("GET", "/thing").status, 200)
        self.assertEqual(app.handle("POST", "/thing").status, 200)

    def test_trailing_slash_is_significant(self):
        response = make_app().handle("GET", "/hello/")
        self.assertEqual(response.status, 404)

    def test_head_returns_headers_without_body(self):
        app = App()

        @app.get("/item")
        def item(request):
            return Response(
                status=200, headers={"X-Kind": "item"}, body=b"payload"
            )

        response = app.handle("HEAD", "/item")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.headers.get("X-Kind"), "item")
        self.assertEqual(response.body, b"")

    def test_unhandled_exception_is_500(self):
        app = App()

        @app.get("/boom")
        def boom(request):
            raise RuntimeError("boom")

        response = app.handle("GET", "/boom")
        self.assertEqual(response.status, 500)
        self.assertEqual(response.body, b"Internal Server Error")

    def test_http_error_keeps_status_and_message(self):
        app = App()

        @app.get("/bad")
        def bad(request):
            raise BadRequest("nope")

        response = app.handle("GET", "/bad")
        self.assertEqual(response.status, 400)
        self.assertEqual(response.body, b"nope")

    def test_query_string_single_value(self):
        app = App()

        @app.get("/search")
        def search(request):
            return Response(body=request.query.get("q", "").encode())

        response = app.handle("GET", "/search?q=widgets")
        self.assertEqual(response.body, b"widgets")

    def test_query_string_percent_decoding(self):
        app = App()

        @app.get("/search")
        def search(request):
            return Response(body=request.query.get("q", "").encode())

        response = app.handle("GET", "/search?q=a%20b")
        self.assertEqual(response.body, b"a b")

    def test_json_request_body(self):
        app = App()

        @app.post("/count")
        def count(request):
            data = request.json()
            return Response(body=str(data["count"]).encode())

        response = app.handle(
            "POST",
            "/count",
            headers={"Content-Type": "application/json"},
            body=b'{"count": 3}',
        )
        self.assertEqual(response.status, 200)
        self.assertEqual(response.body, b"3")

    def test_text_request_body(self):
        app = App()

        @app.post("/echo")
        def echo(request):
            return Response(body=request.body)

        response = app.handle("POST", "/echo", body="text")
        self.assertEqual(response.body, b"text")

    def test_response_headers_are_case_insensitive(self):
        app = App()

        @app.get("/header")
        def header(request):
            return Response(headers={"X-Trace": "abc"})

        response = app.handle("GET", "/header")
        self.assertEqual(response.headers.get("x-trace"), "abc")
        self.assertIn("X-TRACE", response.headers)

    def test_request_header_with_exact_case(self):
        app = App()

        @app.get("/token")
        def token(request):
            return Response(body=(request.headers.get("X-Token") or "").encode())

        response = app.handle("GET", "/token", headers={"X-Token": "secret"})
        self.assertEqual(response.body, b"secret")


if __name__ == "__main__":
    unittest.main()
