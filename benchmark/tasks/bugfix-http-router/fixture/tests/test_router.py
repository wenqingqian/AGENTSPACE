import unittest

from webframe import App, Response


class RouterTests(unittest.TestCase):
    def test_pattern_must_start_with_slash(self):
        app = App()
        with self.assertRaises(ValueError):
            app.route("hello")(lambda request: Response())

    def test_duplicate_parameter_names_are_rejected(self):
        app = App()
        with self.assertRaises(ValueError):
            app.route("/a/<id>/<id>")(lambda request, id: Response())

    def test_malformed_parameter_is_rejected(self):
        app = App()
        with self.assertRaises(ValueError):
            app.route("/a/<id")(lambda request: Response())

    def test_parameter_does_not_match_an_empty_segment(self):
        app = App()

        @app.get("/files/<name>")
        def file(request, name):
            return Response(body=name.encode())

        self.assertEqual(app.handle("GET", "/files/").status, 404)

    def test_literal_segments_match_exactly(self):
        app = App()

        @app.get("/exact")
        def exact(request):
            return Response(body=b"exact")

        self.assertEqual(app.handle("GET", "/exact").status, 200)
        self.assertEqual(app.handle("GET", "/Exact").status, 404)
        self.assertEqual(app.handle("GET", "/exact/more").status, 404)

    def test_handler_sees_params_mapping(self):
        app = App()

        @app.get("/users/<user_id>")
        def user(request, user_id):
            return Response(body=request.params["user_id"].encode())

        response = app.handle("GET", "/users/42")
        self.assertEqual(response.body, b"42")

    def test_repeated_registration_replaces_handler(self):
        app = App()

        @app.get("/value")
        def first(request):
            return Response(body=b"first")

        @app.get("/value")
        def second(request):
            return Response(body=b"second")

        response = app.handle("GET", "/value")
        self.assertEqual(response.body, b"second")


if __name__ == "__main__":
    unittest.main()
