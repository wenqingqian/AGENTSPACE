"""Behavioral tests for the public searchindex API."""

import unittest

from searchindex import Index


DOCS = [
    ("d1", "Cat cat dog"),
    ("d2", "dog dog"),
    ("d3", "cat"),
]


class SearchTest(unittest.TestCase):
    def test_single_term_orders_by_frequency(self):
        index = Index(DOCS)
        self.assertEqual(index.search("cat"), ["d1", "d3"])
        self.assertEqual(index.search("dog"), ["d2", "d1"])

    def test_ties_break_by_doc_id_ascending(self):
        index = Index([("b", "cat"), ("a", "cat cat"), ("c", "cat")])
        # b and c tie at 1, a scores 2.
        self.assertEqual(index.search("cat"), ["a", "b", "c"])

    def test_limit(self):
        docs = [("d%02d" % i, "word") for i in range(12)]
        index = Index(docs)
        self.assertEqual(index.search("word"), ["d%02d" % i for i in range(10)])
        self.assertEqual(index.search("word", limit=3), ["d00", "d01", "d02"])
        self.assertEqual(index.search("word", limit=0), [])
        self.assertEqual(len(index.search("word", limit=50)), 12)

    def test_empty_and_unknown_queries(self):
        index = Index(DOCS)
        self.assertEqual(index.search(""), [])
        self.assertEqual(index.search("!!! ---"), [])
        self.assertEqual(index.search("zebra"), [])
        self.assertEqual(index.search("cat zebra"), ["d1", "d3"])

    def test_repeated_query_terms_add_weight(self):
        index = Index([("d1", "aaa aaa"), ("d2", "bbb bbb bbb")])
        # Single occurrence each: d2 has the higher score.
        self.assertEqual(index.search("aaa bbb"), ["d2", "d1"])
        # The duplicated aaa term outweighs d2.
        self.assertEqual(index.search("aaa aaa bbb"), ["d1", "d2"])

    def test_tokenization(self):
        index = Index(
            [
                ("a", "Hello, WORLD!"),
                ("b", "foo_bar baz9"),
                ("c", "abc123"),
            ]
        )
        self.assertEqual(index.search("world"), ["a"])
        self.assertEqual(index.search("hello"), ["a"])
        self.assertEqual(index.search("foo"), ["b"])
        self.assertEqual(index.search("bar"), ["b"])
        self.assertEqual(index.search("baz9"), ["b"])
        self.assertEqual(index.search("abc"), [])
        self.assertEqual(index.search("abc123"), ["c"])

    def test_documents_are_lowercased_but_ids_are_not(self):
        index = Index([("Doc", "Word"), ("doc", "word word")])
        self.assertEqual(index.search("WORD"), ["doc", "Doc"])

    def test_generator_input_and_len(self):
        def pairs():
            yield ("x", "one two")
            yield ("y", "two")

        index = Index(pairs())
        self.assertEqual(len(index), 2)
        self.assertEqual(index.search("two"), ["x", "y"])

    def test_duplicate_doc_id_rejected(self):
        with self.assertRaises(ValueError):
            Index([("a", "x"), ("a", "y")])

    def test_bad_input_rejected(self):
        with self.assertRaises(TypeError):
            Index(["not-a-pair"])
        with self.assertRaises(TypeError):
            Index([("a", 3)])
        with self.assertRaises(ValueError):
            Index([("", "x")])
        index = Index(DOCS)
        with self.assertRaises(TypeError):
            index.search(3)
        with self.assertRaises(TypeError):
            index.search("cat", limit=True)
        with self.assertRaises(ValueError):
            index.search("cat", limit=-1)


if __name__ == "__main__":
    unittest.main()
