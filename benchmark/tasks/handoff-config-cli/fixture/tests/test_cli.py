import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class CliTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="configkit-cli-")
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def write(self, name, data):
        path = os.path.join(self.tmp, name)
        with open(path, "w", encoding="utf-8") as handle:
            json.dump(data, handle)
        return path

    def run_cli(self, *args, **extra_env):
        environ = {
            "PATH": os.environ.get("PATH", ""),
            "HOME": self.tmp,
            "PYTHONDONTWRITEBYTECODE": "1",
        }
        environ.update(extra_env)
        return subprocess.run(
            [sys.executable, "-B", "-m", "configkit"] + list(args),
            cwd=ROOT,
            env=environ,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )

    def test_get_prints_one_value(self):
        config = self.write("config.json", {"db": {"port": 5432}})
        proc = self.run_cli(
            "--no-user", "--no-project", "--config", config, "--get", "db.port"
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout.strip(), "5432")

    def test_set_overrides_a_file_value(self):
        config = self.write("config.json", {"db": {"port": 5432}})
        proc = self.run_cli(
            "--no-user", "--no-project", "--config", config,
            "--set", "db.port=6000", "--get", "db.port",
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout.strip(), "6000")

    def test_whole_config_is_printed_as_json(self):
        config = self.write("config.json", {"name": "demo", "port": 8080})
        proc = self.run_cli(
            "--no-user", "--no-project", "--config", config
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(json.loads(proc.stdout), {"name": "demo", "port": 8080})

    def test_missing_key_exits_with_status_one(self):
        proc = self.run_cli("--no-user", "--no-project", "--get", "missing")
        self.assertEqual(proc.returncode, 1)
        self.assertIn("key not found", proc.stderr)

    def test_environment_layer_is_visible(self):
        proc = self.run_cli(
            "--no-user", "--no-project", "--get", "greeting",
            CONFIGKIT_GREETING="hello",
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(json.loads(proc.stdout), "hello")

    def test_invalid_override_exits_with_status_one(self):
        proc = self.run_cli("--no-user", "--no-project", "--set", "broken")
        self.assertEqual(proc.returncode, 1)
        self.assertIn("configkit: error:", proc.stderr)

    def test_no_project_flag_skips_discovery(self):
        proc = self.run_cli("--no-user", "--no-project", "--get", "anything")
        self.assertEqual(proc.returncode, 1)


if __name__ == "__main__":
    unittest.main()
