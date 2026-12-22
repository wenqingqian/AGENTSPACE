import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.parse_span('2:6') == (2, 6))


if __name__ == '__main__':
    unittest.main()
