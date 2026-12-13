import importlib.util
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "simulator_idle", Path(__file__).resolve().parents[1] / "wait_for_simulator_idle.py")
idle = importlib.util.module_from_spec(spec)
spec.loader.exec_module(idle)


def sample(percent):
    return subprocess.CompletedProcess([], 0, stdout=(
        "CPU usage: 0.0% user, 0.0% sys, 100.0% idle\n"
        f"CPU usage: 10.0% user, 10.0% sys, {percent}% idle\n"))


class SimulatorIdleTests(unittest.TestCase):
    def test_busy_interval_resets_stability_and_ignores_lifetime_average(self):
        log = io.StringIO()
        with patch.object(idle.subprocess, "run", side_effect=[
            sample(60), sample(70), sample(20), sample(55), sample(65), sample(80),
        ]) as run:
            idle.wait_for_idle(180, log)
        self.assertEqual(run.call_count, 6)
        self.assertIn("20% idle", log.getvalue())

    def test_unavailable_measurement_fails_instead_of_starting_test(self):
        for output in ("", "CPU usage: 100% idle\n", sample(101).stdout):
            with self.subTest(output=output), patch.object(idle.subprocess, "run", return_value=
                    subprocess.CompletedProcess([], 0, stdout=output)):
                with self.assertRaises(ValueError):
                    idle.wait_for_idle(180, io.StringIO())

    def test_continuous_load_expires_setup_deadline(self):
        with patch.object(idle.time, "monotonic", side_effect=[0, 1, 181]), \
                patch.object(idle.subprocess, "run", return_value=sample(20)):
            with self.assertRaises(TimeoutError):
                idle.wait_for_idle(180, io.StringIO())


if __name__ == "__main__":
    unittest.main()
