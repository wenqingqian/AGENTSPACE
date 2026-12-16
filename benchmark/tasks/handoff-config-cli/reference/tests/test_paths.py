import json
import os
import shutil
import tempfile
import unittest

from configkit import load_config


class PathTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="configkit-paths-")
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def write(self, name, data):
        path = os.path.join(self.tmp, name)
        with open(path, "w", encoding="utf-8") as handle:
            json.dump(data, handle)
        return path

    def test_non_path_keys_are_untouched(self):
        project = self.write("project.json", {"message": "./not/a/path"})
        result = load_config(
            project_path=project, user_path=None, environ={}
        )
        self.assertEqual(result["message"], "./not/a/path")

    def test_absolute_paths_are_untouched(self):
        project = self.write("project.json", {"cache_dir": "/var/cache/demo"})
        result = load_config(
            project_path=project, user_path=None, environ={}
        )
        self.assertEqual(result["cache_dir"], "/var/cache/demo")

    def test_tilde_paths_are_untouched(self):
        project = self.write("project.json", {"cache_dir": "~/cache"})
        result = load_config(
            project_path=project, user_path=None, environ={}
        )
        self.assertEqual(result["cache_dir"], "~/cache")

    def test_empty_paths_are_untouched(self):
        project = self.write("project.json", {"log_path": ""})
        result = load_config(
            project_path=project, user_path=None, environ={}
        )
        self.assertEqual(result["log_path"], "")

    def test_expanded_absolute_path_is_untouched(self):
        project = self.write("project.json", {"cache_dir": "${BASE}/cache"})
        result = load_config(
            project_path=project,
            user_path=None,
            environ={"BASE": "/var/tmp"},
        )
        self.assertEqual(result["cache_dir"], "/var/tmp/cache")


if __name__ == "__main__":
    unittest.main()
