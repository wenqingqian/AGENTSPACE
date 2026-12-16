import unittest

from webframe import Headers, Request, Response
from webframe.request import parse_query


class QueryTests(unittest.TestCase):
    def test_parses_one_value(self):
        query = parse_query("q=widgets")
        self.assertEqual(query.get("q"), "widgets")
        self.assertEqual(query.getall("q"), ["widgets"])

    def test_component_without_equals_has_empty_value(self):
        query = parse_query("flag&name=demo")
        self.assertEqual(query.get("flag"), "")
        self.assertEqual(query.get("name"), "demo")

    def test_empty_components_are_ignored(self):
        query = parse_query("a=1&&b=2&")
        self.assertEqual(query.items(), [("a", "1"), ("b", "2")])

    def test_percent_decoding(self):
        query = parse_query("path=%2Ftmp%2Fdemo&space=a%20b")
        self.assertEqual(query.get("path"), "/tmp/demo")
        self.assertEqual(query.get("space"), "a b")

    def test_missing_name(self):
        query = parse_query("q=widgets")
        self.assertIsNone(query.get("missing"))
        self.assertEqual(query.getall("missing"), [])
        self.assertEqual(query.get("missing", "fallback"), "fallback")
        with self.assertRaises(KeyError):
            query["missing"]

    def test_len_counts_pairs(self):
        query = parse_query("a=1&b=2")
        self.assertEqual(len(query), 2)


class RequestTests(unittest.TestCase):
    def test_method_is_uppercased(self):
        request = Request("get", "/", parse_query(""), headers={}, body=b"")
        self.assertEqual(request.method, "GET")

    def test_text_body_is_encoded(self):
        request = Request("POST", "/", parse_query(""), headers={}, body="text")
        self.assertEqual(request.body, b"text")

    def test_json_body(self):
        request = Request(
            "POST",
            "/",
            parse_query(""),
            headers={"Content-Type": "application/json"},
            body=b'{"count": 3}',
        )
        self.assertEqual(request.json(), {"count": 3})

    def test_json_content_type_with_parameters(self):
        request = Request(
            "POST",
            "/",
            parse_query(""),
            headers={"Content-Type": "application/json; charset=utf-8"},
            body=b"[1, 2]",
        )
        self.assertEqual(request.json(), [1, 2])


class HeaderTests(unittest.TestCase):
    def test_lookup_is_case_insensitive(self):
        headers = Headers({"X-Trace": "abc"})
        self.assertEqual(headers.get("x-trace"), "abc")
        self.assertEqual(headers["X-TRACE"], "abc")
        self.assertIn("x-Trace", headers)

    def test_original_spelling_is_kept(self):
        headers = Headers({"X-Trace": "abc"})
        headers["x-trace"] = "def"
        self.assertEqual(headers.items(), [("X-Trace", "def")])

    def test_missing_header(self):
        headers = Headers({})
        self.assertIsNone(headers.get("x"))
        self.assertEqual(headers.get("x", "fallback"), "fallback")
        with self.assertRaises(KeyError):
            headers["x"]


class ResponseTests(unittest.TestCase):
    def test_string_body_is_encoded(self):
        response = Response(body="hello")
        self.assertEqual(response.body, b"hello")

    def test_default_status(self):
        self.assertEqual(Response().status, 200)


if __name__ == "__main__":
    unittest.main()
