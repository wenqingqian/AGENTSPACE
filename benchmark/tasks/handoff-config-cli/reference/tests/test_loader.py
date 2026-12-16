import json
import os
import shutil
import tempfile
import unittest

from configkit import ConfigError, load_config


class LoaderTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="configkit-test-")
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def write(self, name, data):
        path = os.path.join(self.tmp, name)
        with open(path, "w", encoding="utf-8") as handle:
            if isinstance(data, str):
                handle.write(data)
            else:
                json.dump(data, handle)
        return path

    def load(self, **kwargs):
        options = {
            "user_path": None,
            "project_path": None,
            "environ": {},
        }
        options.update(kwargs)
        return load_config(**options)

    def test_defaults_only(self):
        self.assertEqual(self.load(defaults={"a": 1}), {"a": 1})

    def test_project_overrides_defaults(self):
        project = self.write("project.json", {"a": 2})
        result = self.load(defaults={"a": 1}, project_path=project)
        self.assertEqual(result["a"], 2)

    def test_user_and_project_are_merged(self):
        user = self.write("user.json", {"a": 1, "b": 1})
        project = self.write("project.json", {"a": 2})
        result = self.load(user_path=user, project_path=project)
        self.assertEqual(result, {"a": 2, "b": 1})

    def test_nested_mappings_are_merged(self):
        user = self.write("user.json", {"db": {"host": "db.local", "port": 5432}})
        project = self.write("project.json", {"db": {"port": 6000}})
        result = self.load(user_path=user, project_path=project)
        self.assertEqual(result["db"], {"host": "db.local", "port": 6000})

    def test_lists_are_replaced(self):
        user = self.write("user.json", {"tags": ["one", "two"]})
        project = self.write("project.json", {"tags": ["three"]})
        result = self.load(user_path=user, project_path=project)
        self.assertEqual(result["tags"], ["three"])

    def test_extra_config_file_applies_after_project(self):
        project = self.write("project.json", {"value": "project"})
        extra = self.write("extra.json", {"value": "extra"})
        result = self.load(
            project_path=project, config_files=[extra]
        )
        self.assertEqual(result["value"], "extra")

    def test_environment_layer_adds_values(self):
        result = self.load(environ={"CONFIGKIT_DB__HOST": "db.internal"})
        self.assertEqual(result, {"db": {"host": "db.internal"}})

    def test_non_prefixed_variables_are_ignored(self):
        result = self.load(environ={"HOME": "/home/user", "CONFIGKIT_MODE": "test"})
        self.assertEqual(result, {"mode": "test"})

    def test_overrides_win_over_environment(self):
        result = self.load(
            environ={"CONFIGKIT_MODE": "environment"},
            overrides=["mode=override"],
        )
        self.assertEqual(result["mode"], "override")

    def test_dotted_override_creates_nested_mapping(self):
        result = self.load(overrides=["db.host=db.local", "db.port=5432"])
        self.assertEqual(result, {"db": {"host": "db.local", "port": 5432}})

    def test_invalid_json_raises(self):
        project = self.write("broken.json", "{not json")
        with self.assertRaises(ConfigError):
            self.load(project_path=project)

    def test_non_object_root_raises(self):
        project = self.write("list.json", [1, 2, 3])
        with self.assertRaises(ConfigError):
            self.load(project_path=project)

    def test_undefined_variable_raises(self):
        project = self.write("project.json", {"name": "${MISSING}"})
        with self.assertRaises(ConfigError):
            self.load(project_path=project)

    def test_environment_expansion(self):
        project = self.write("project.json", {"name": "${APP_NAME}"})
        result = self.load(project_path=project, environ={"APP_NAME": "demo"})
        self.assertEqual(result["name"], "demo")

    def test_absolute_path_value_is_unchanged(self):
        project = self.write("project.json", {"cache_path": "/var/cache/demo"})
        result = self.load(project_path=project)
        self.assertEqual(result["cache_path"], "/var/cache/demo")

    def test_defaults_are_not_mutated(self):
        defaults = {"db": {"host": "localhost"}, "tags": ["a"]}
        project = self.write("project.json", {"db": {"port": 5432}, "tags": ["b"]})
        self.load(defaults=defaults, project_path=project, overrides=["db.host=db.local"])
        self.assertEqual(defaults, {"db": {"host": "localhost"}, "tags": ["a"]})


if __name__ == "__main__":
    unittest.main()
