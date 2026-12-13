import importlib.util
import io
from pathlib import Path
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "simulator_idle", Path(__file__).resolve().parents[1] / "wait_for_simulator_idle.py")
idle = importlib.util.module_from_spec(spec)
spec.loader.exec_module(idle)


def samples(percentages, initial=(500, 500, 9000, 0)):
    user, system, idle_ticks, nice = initial
    yield initial
    for percent in percentages:
        user = (user + 100 - percent) & 0xffffffff
        idle_ticks = (idle_ticks + percent) & 0xffffffff
        yield user, system, idle_ticks, nice


class Clock:
    def __init__(self):
        self.now = 0

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


class SimulatorIdleTests(unittest.TestCase):
    def run_samples(self, readings, timeout=180):
        clock = Clock()
        log = io.StringIO()
        with patch.object(idle, "_host_cpu_ticks", return_value=iter(readings).__next__), \
                patch.object(idle.time, "monotonic", side_effect=clock.monotonic), \
                patch.object(idle.time, "sleep", side_effect=clock.sleep):
            idle.wait_for_idle(timeout, log)
        return clock.now, log.getvalue()

    def test_busy_interval_resets_stability_and_ignores_lifetime_average(self):
        elapsed, log = self.run_samples(samples([60, 70, 20, 55, 65, 80]))
        self.assertEqual(elapsed, 12)
        self.assertIn("20.00% idle", log)

    def test_unavailable_measurement_fails_instead_of_starting_test(self):
        with self.assertRaises(ValueError):
            self.run_samples([(1, 2, 3, 4), (1, 2, 3, 4)])
        with patch.object(idle, "_host_cpu_ticks", side_effect=OSError("kernel API unavailable")):
            with self.assertRaises(OSError):
                idle.wait_for_idle(180, io.StringIO())

    def test_continuous_load_expires_setup_deadline(self):
        with self.assertRaises(TimeoutError):
            self.run_samples(samples([20] * 90))

    def test_counter_wrap_preserves_interval_idle_fraction(self):
        elapsed, _ = self.run_samples(samples([60, 60, 60], (2**32 - 20, 0, 2**32 - 80, 0)))
        self.assertEqual(elapsed, 6)

    def test_threshold_requires_three_complete_idle_intervals(self):
        elapsed, _ = self.run_samples(samples([49, 50, 50, 50]))
        self.assertEqual(elapsed, 8)

    def test_good_samples_cannot_admit_at_or_after_deadline(self):
        with self.assertRaises(TimeoutError):
            self.run_samples(samples([80, 80, 80]), timeout=5)


if __name__ == "__main__":
    unittest.main()
