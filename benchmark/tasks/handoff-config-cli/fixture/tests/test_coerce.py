import unittest

from configkit import load_config


def overrides(*values):
    return load_config(
        user_path=None,
        project_path=None,
        environ={},
        overrides=list(values),
    )


class CoercionTests(unittest.TestCase):
    def test_integers(self):
        result = overrides("count=42", "delta=-7", "zero=0")
        self.assertEqual(result["count"], 42)
        self.assertEqual(result["delta"], -7)
        self.assertEqual(result["zero"], 0)

    def test_floats(self):
        result = overrides("ratio=0.5", "negative=-1.25")
        self.assertEqual(result["ratio"], 0.5)
        self.assertEqual(result["negative"], -1.25)

    def test_true_words(self):
        result = overrides("a=true", "b=YES", "c=on")
        self.assertIs(result["a"], True)
        self.assertIs(result["b"], True)
        self.assertIs(result["c"], True)

    def test_false_words(self):
        result = overrides("a=false", "b=no", "c=off")
        self.assertIs(result["a"], False)
        self.assertIs(result["b"], False)
        self.assertIs(result["c"], False)

    def test_other_words_stay_strings(self):
        result = overrides("a=Null", "b=NULL", "c=none")
        self.assertEqual(result["a"], "Null")
        self.assertEqual(result["b"], "NULL")
        self.assertEqual(result["c"], "none")

    def test_leading_zero_is_a_string(self):
        self.assertEqual(overrides("value=01")["value"], "01")

    def test_empty_value_is_empty_string(self):
        self.assertEqual(overrides("value=")["value"], "")

    def test_values_are_not_trimmed(self):
        self.assertEqual(overrides("value= spaced ")["value"], " spaced ")

    def test_environment_values_are_coerced(self):
        result = load_config(
            user_path=None,
            project_path=None,
            environ={"CONFIGKIT_PORT": "8080", "CONFIGKIT_DEBUG": "yes"},
        )
        self.assertEqual(result["port"], 8080)
        self.assertIs(result["debug"], True)


if __name__ == "__main__":
    unittest.main()
