import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.round_ratio(6, 3) == 2.0)


if __name__ == '__main__':
    unittest.main()
