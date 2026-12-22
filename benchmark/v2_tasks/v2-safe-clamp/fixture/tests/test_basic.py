import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.clamp_int(5, 0, 10) == 5)


if __name__ == '__main__':
    unittest.main()
