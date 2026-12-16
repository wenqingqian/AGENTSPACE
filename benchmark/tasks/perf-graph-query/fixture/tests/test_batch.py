import os
import tempfile
import unittest

from graphkit import Graph, run_batch


class BatchTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = os.path.join(directory.name, "graph.txt")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(
                "0 1\n"
                "1 2\n"
                "3 3\n"
                "node 8\n"
            )
        self.graph = Graph.load(path)

    def test_results_follow_query_order(self):
        queries = [
            ("reach", 0, 2),
            ("dist", 0, 2),
            ("reach", 0, 3),
            ("dist", 0, 3),
            ("dist", 3, 3),
            ("reach", 8, 8),
        ]
        expected = [1, 2, 0, -1, 0, 1]
        self.assertEqual(run_batch(self.graph, queries), expected)
        self.assertEqual(self.graph.run_batch(queries), expected)

    def test_repeated_queries_repeat_results(self):
        queries = [("dist", 0, 2), ["dist", 0, 2], ("reach", 2, 0)]
        self.assertEqual(run_batch(self.graph, queries), [2, 2, 0])

    def test_accepts_any_iterable(self):
        queries = (query for query in [("reach", 0, 1), ("dist", 1, 2)])
        self.assertEqual(run_batch(self.graph, queries), [1, 1])

    def test_empty_batch(self):
        self.assertEqual(run_batch(self.graph, []), [])

    def test_unknown_kind(self):
        with self.assertRaises(ValueError):
            run_batch(self.graph, [("path", 0, 1)])

    def test_unknown_node_propagates(self):
        with self.assertRaises(KeyError):
            run_batch(self.graph, [("dist", 0, 77)])


if __name__ == "__main__":
    unittest.main()
