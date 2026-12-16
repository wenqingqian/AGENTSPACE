import os
import tempfile
import unittest

from graphkit import Graph


class GraphFileTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)

    def write(self, text):
        path = os.path.join(self.directory.name, "graph.txt")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        return path

    def test_declarations_comments_and_implicit_nodes(self):
        path = self.write(
            "# a small network\n"
            "\n"
            "node 10\n"
            "10 11\n"
            "11 12  \n"
            "  # indented comment\n"
            "node 99\n"
        )
        graph = Graph.load(path)
        self.assertEqual(graph.nodes(), [10, 11, 12, 99])
        self.assertEqual(graph.edge_count(), 2)
        self.assertEqual(graph.neighbors(10), [11])
        self.assertEqual(graph.neighbors(12), [])
        self.assertEqual(graph.neighbors(99), [])

    def test_duplicate_edges_collapse(self):
        path = self.write("1 2\n1 2\n2 1\n2 1\n1 1\n")
        graph = Graph.load(path)
        self.assertEqual(graph.edge_count(), 3)
        self.assertEqual(graph.neighbors(1), [1, 2])
        self.assertEqual(graph.neighbors(2), [1])

    def test_malformed_line_reports_line_number(self):
        path = self.write("1 2\n1 two\n")
        with self.assertRaises(ValueError) as caught:
            Graph.load(path)
        self.assertIn("line 2", str(caught.exception))

    def test_node_record_requires_one_argument(self):
        path = self.write("node 1 2\n")
        with self.assertRaises(ValueError) as caught:
            Graph.load(path)
        self.assertIn("line 1", str(caught.exception))

    def test_negative_node_id(self):
        path = self.write("1 -2\n")
        with self.assertRaises(ValueError) as caught:
            Graph.load(path)
        self.assertIn("line 1", str(caught.exception))

    def test_unknown_node_raises_key_error(self):
        path = self.write("1 2\n")
        graph = Graph.load(path)
        for call in (
            lambda: graph.neighbors(7),
            lambda: graph.reachable(7, 1),
            lambda: graph.distance(1, 7),
        ):
            with self.assertRaises(KeyError):
                call()


if __name__ == "__main__":
    unittest.main()
