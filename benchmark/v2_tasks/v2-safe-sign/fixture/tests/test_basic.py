import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.clean_code('abc') == 'abc')


if __name__ == '__main__':
    unittest.main()
