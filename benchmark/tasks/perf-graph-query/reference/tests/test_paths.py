import os
import tempfile
import unittest

from graphkit import Graph


class PathTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = os.path.join(directory.name, "graph.txt")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(
                "node 0\n"
                "0 1\n"
                "1 2\n"
                "2 0\n"
                "node 3\n"
                "3 4\n"
                "5 5\n"
                "node 6\n"
            )
        self.graph = Graph.load(path)

    def test_reachability(self):
        graph = self.graph
        self.assertTrue(graph.reachable(0, 2))
        self.assertTrue(graph.reachable(2, 1))
        self.assertTrue(graph.reachable(0, 0))
        self.assertTrue(graph.reachable(6, 6))
        self.assertFalse(graph.reachable(0, 3))
        self.assertFalse(graph.reachable(4, 3))
        self.assertFalse(graph.reachable(6, 0))

    def test_distances(self):
        graph = self.graph
        self.assertEqual(graph.distance(0, 0), 0)
        self.assertEqual(graph.distance(0, 1), 1)
        self.assertEqual(graph.distance(0, 2), 2)
        self.assertEqual(graph.distance(2, 1), 2)
        self.assertEqual(graph.distance(3, 4), 1)
        self.assertEqual(graph.distance(4, 3), -1)
        self.assertEqual(graph.distance(6, 0), -1)
        self.assertEqual(graph.distance(5, 5), 0)

    def test_neighbors_are_sorted_and_unique(self):
        self.assertEqual(self.graph.neighbors(0), [1])
        self.assertEqual(self.graph.neighbors(3), [4])
        self.assertEqual(self.graph.neighbors(4), [])
        self.assertEqual(self.graph.neighbors(5), [5])

    def test_edge_count_excludes_duplicates(self):
        self.assertEqual(self.graph.edge_count(), 5)


if __name__ == "__main__":
    unittest.main()
