"""Game mode's governor (backends/game-governor.py): what it decides as load and heat change — simulated, 3 s a tick."""
import unittest

from halotest import load

gg = load("backends/game-governor.py")


def run(gov, seconds, start=0, **s):
    """Feed the same sample for `seconds`; return (last decision, end time)."""
    sample = {"cpu_load": 10, "gpu_load": None, "cpu_temp": 60, "gpu_temp": None, "on_battery": False}
    sample.update(s)
    t, out = start, None
    while t < start + seconds:
        out = gov.step(sample, t)
        t += 3
    return out, t


class Demand(unittest.TestCase):
    def test_light_game_stays_quiet_and_saving(self):
        g = gg.Governor("auto")
        out, _ = run(g, 120, cpu_load=12, gpu_load=15, cpu_temp=62, gpu_temp=50)
        self.assertEqual(out, {"profile": "power-saver", "fans": "auto", "cap": 100})

    def test_heavy_game_gets_performance_and_fans(self):
        g = gg.Governor("auto")
        out, _ = run(g, 180, cpu_load=50, gpu_load=95, cpu_temp=72, gpu_temp=68)
        self.assertEqual(out["profile"], "performance")
        self.assertEqual(out["fans"], "max")

    def test_a_short_spike_does_not_switch(self):
        g = gg.Governor("auto")
        _, t = run(g, 90, cpu_load=10)
        out, t = run(g, 9, t, cpu_load=100)                # a loading screen
        out, _ = run(g, 30, t, cpu_load=10)
        self.assertEqual(out["profile"], "power-saver")

    def test_cool_is_a_step_lower(self):
        g = gg.Governor("cool")
        out, _ = run(g, 180, cpu_load=50, gpu_load=95, cpu_temp=70)
        self.assertEqual(out["profile"], "balanced")

    def test_battery_never_performance(self):
        g = gg.Governor("full")
        out, _ = run(g, 60, gpu_load=95, on_battery=True)
        self.assertEqual(out["profile"], "balanced")


class Heat(unittest.TestCase):
    def test_near_the_limit_fans_go_up_then_back(self):
        g = gg.Governor("auto")
        out, t = run(g, 30, cpu_temp=84)                   # 6 °C under 90
        self.assertEqual(out["fans"], "max")
        out, t = run(g, 30, t, cpu_temp=70)
        self.assertEqual(out["fans"], "max")               # sticks a while
        out, _ = run(g, 60, t, cpu_temp=70)
        self.assertEqual(out["fans"], "auto")

    def test_over_the_limit_steps_down_then_recovers(self):
        g = gg.Governor("full", cpu_limit=85)
        out, t = run(g, 30, gpu_load=95, cpu_temp=70)
        self.assertEqual(out["profile"], "performance")
        out, t = run(g, 20, t, gpu_load=95, cpu_temp=88)
        self.assertEqual(out["profile"], "balanced")       # one step
        out, t = run(g, 120, t, gpu_load=95, cpu_temp=88)
        self.assertEqual(out["profile"], "power-saver")
        self.assertLess(out["cap"], 100)                   # then the CPU's top speed
        self.assertEqual(out["fans"], "max")
        for _ in range(20):
            out, t = run(g, 30, t, gpu_load=95, cpu_temp=70)
        self.assertEqual(out, {"profile": "performance", "fans": "max", "cap": 100})

    def test_a_one_off_jump_does_not_start_the_fans(self):
        g = gg.Governor("auto")
        _, t = run(g, 30, cpu_temp=57)
        out, t = run(g, 3, t, cpu_temp=75)                 # a loading screen
        self.assertEqual(out["fans"], "auto")
        out, t = run(g, 3, t, cpu_temp=78)                 # still climbing, 12 °C from the limit
        self.assertEqual(out["fans"], "max")

    def test_gpu_limit_counts_too(self):
        g = gg.Governor("full", gpu_limit=80)
        out, _ = run(g, 60, gpu_load=95, cpu_temp=60, gpu_temp=84)
        self.assertNotEqual(out["profile"], "performance")

    def test_ceiling_is_never_passed(self):
        g = gg.Governor("auto", ceiling=80)
        out, _ = run(g, 60, cpu_load=20)
        self.assertEqual(out["cap"], 80)

    def test_quiet_fans_wait_for_the_limit(self):
        g = gg.Governor("auto", fans="quiet")
        out, _ = run(g, 180, cpu_load=50, gpu_load=95, cpu_temp=80, gpu_temp=70)
        self.assertEqual(out["fans"], "auto")              # heavy, but 10 °C of room
        g = gg.Governor("auto", fans="max")
        out, _ = run(g, 6, cpu_temp=50)
        self.assertEqual(out["fans"], "max")


if __name__ == "__main__":
    unittest.main()
