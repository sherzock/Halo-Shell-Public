"""Per-game fps limit (backends/game-fps.py): its marked block in the game's dxvk.conf, and nothing else touched."""
import os
import tempfile
import unittest

from halotest import load


class GameFps(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.lib = os.path.join(self.tmp.name, "steamapps")
        os.makedirs(os.path.join(self.lib, "common", "Some Game"))
        os.makedirs(os.path.join(self.lib, "compatdata", "123"))
        with open(os.path.join(self.lib, "appmanifest_123.acf"), "w") as f:
            f.write('"AppState"\n{\n\t"appid"\t\t"123"\n\t"installdir"\t\t"Some Game"\n}\n')
        self.gf = load("backends/game-fps.py")
        self.gf.STEAM = self.lib
        self.conf = os.path.join(self.lib, "common", "Some Game", "dxvk.conf")

    def tearDown(self):
        self.tmp.cleanup()

    def test_set_and_clear(self):
        self.assertEqual(self.gf.info("123")["kind"], "proton")
        self.assertEqual(self.gf.set_fps("123", 60)["fps"], 60)
        self.assertIn("dxgi.maxFrameRate = 60", open(self.conf).read())
        self.assertEqual(self.gf.set_fps("123", 120)["fps"], 120)
        self.assertEqual(open(self.conf).read().count("maxFrameRate"), 2)   # replaced, not added
        self.gf.set_fps("123", 0)
        self.assertFalse(os.path.exists(self.conf))                       # it was all ours

    def test_keeps_the_rest(self):
        with open(self.conf, "w") as f:
            f.write("dxgi.syncInterval = 1\n")
        self.gf.set_fps("123", 30)
        self.gf.set_fps("123", 0)
        self.assertEqual(open(self.conf).read(), "dxgi.syncInterval = 1\n")

    def test_native_and_missing(self):
        os.rmdir(os.path.join(self.lib, "compatdata", "123"))
        self.assertEqual(self.gf.info("123")["kind"], "native")
        self.assertEqual(self.gf.info("999")["kind"], "missing")


if __name__ == "__main__":
    unittest.main()
