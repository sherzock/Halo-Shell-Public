"""settings-migrate.py: an older settings.json reaches the current format, and nothing else changes."""
import unittest

from halotest import load

sm = load("hypr:settings-migrate.py")


class Migrate(unittest.TestCase):
    def test_empty_file_gets_the_version(self):
        cfg, notes, v = sm.migrate({})
        self.assertEqual(cfg, {"version": sm.LATEST})
        self.assertEqual((notes, v), ([], 0))

    def test_v1_cava_becomes_the_visualizer_plugin(self):
        old = {"version": 1, "bar": {"cava": False, "end": ["cava", "volume"]},
               "desktop": {"clock": False, "commits": True, "plugins": []}}
        cfg, notes, v = sm.migrate(old)
        self.assertEqual(v, 1)
        self.assertEqual(cfg["bar"], {"end": ["plugin:visualizer", "volume"]})
        self.assertNotIn("desktop", cfg)            # every key in it went, so the empty parent goes too
        self.assertEqual(cfg["plugins"]["off"], ["clock", "visualizer"])
        self.assertTrue(notes)

    def test_input_is_left_alone(self):
        old = {"bar": {"cava": True}}
        sm.migrate(old)
        self.assertEqual(old, {"bar": {"cava": True}})

    def test_current_file_is_unchanged(self):
        cur = {"version": sm.LATEST, "bar": {"end": ["volume"]}, "ui": {"size": "1.2"}}
        cfg, notes, _ = sm.migrate(cur)
        self.assertEqual((cfg, notes), (cur, []))

    def test_twice_is_once(self):
        once, _, _ = sm.migrate({"bar": {"cava": False, "start": ["cava"]}})
        twice, notes, _ = sm.migrate(once)
        self.assertEqual((twice, notes), (once, []))

    def test_bad_version_counts_as_none(self):
        cfg, _, v = sm.migrate({"version": "two"})
        self.assertEqual((cfg["version"], v), (sm.LATEST, 0))

    def test_rename_keeps_a_value_already_there(self):
        cfg = {"a": {"b": 1}, "c": {"d": 2}}
        self.assertEqual(sm.rename(cfg, "a.b", "c.d"), ["a.b dropped (c.d already set)"])
        self.assertEqual(cfg, {"c": {"d": 2}})

    def test_every_step_exists(self):
        self.assertEqual(sorted(sm.STEPS), list(range(1, sm.LATEST + 1)))


if __name__ == "__main__":
    unittest.main()
