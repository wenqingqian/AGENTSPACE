import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.flatten_one([1, 2]) == [1, 2])


if __name__ == '__main__':
    unittest.main()
