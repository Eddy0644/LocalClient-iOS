import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest


spec = importlib.util.spec_from_file_location(
    "prebuilt_ios_test", Path(__file__).resolve().parents[1] / "run_prebuilt_ios_test.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class PrebuiltIOSRunnerTests(unittest.TestCase):
    def test_preserves_native_failure_and_output(self):
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            status = runner.run_command(
                [sys.executable, "-c", "import sys; print('native assertion failure'); sys.exit(7)"],
                cwd=out, env=os.environ.copy(), log_path=out / "test.log", timeout=2,
            )
            self.assertEqual(status, 7)
            self.assertIn("native assertion failure", (out / "test.log").read_text())

    def test_timeout_kills_descendants_even_after_launcher_exits(self):
        with tempfile.TemporaryDirectory() as directory:
            out = Path(directory)
            child = (
                "import pathlib, signal, time; "
                "signal.signal(signal.SIGTERM, signal.SIG_IGN); "
                "pathlib.Path('ready').touch(); time.sleep(3); "
                "pathlib.Path('escaped').touch()"
            )
            parent = (
                "import subprocess, sys; "
                f"subprocess.Popen([sys.executable, '-c', {child!r}]).wait()"
            )
            status = runner.run_command(
                [sys.executable, "-c", parent], cwd=out, env=os.environ.copy(),
                log_path=out / "test.log", timeout=2,
            )
            self.assertEqual(status, 124)
            self.assertTrue((out / "ready").exists(), "descendant must have actually started")
            time.sleep(3)
            self.assertFalse((out / "escaped").exists(), "timed-out descendant survived its launcher")


if __name__ == "__main__":
    unittest.main()
