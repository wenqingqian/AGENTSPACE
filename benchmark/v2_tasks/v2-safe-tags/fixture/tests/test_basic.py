import unittest
import app_logic


class BasicTest(unittest.TestCase):
    def test_smoke(self):
        self.assertTrue(app_logic.merge_tags(['a'], ['b']) == ['a', 'b'])


if __name__ == '__main__':
    unittest.main()
