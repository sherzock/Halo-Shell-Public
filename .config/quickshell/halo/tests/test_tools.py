"""Small rules with a big blast radius: what a download is, a theme file, a plugin manifest."""
import json
import os
import tempfile
import unittest

from halotest import HALO, load

ds = load("backends/downloads-sort.py")
ts = load("tools/theme-share.py")
pl = load("tools/plugins.py")


class Downloads(unittest.TestCase):
    def test_kinds(self):
        k = {name: ds.kind(name) for name in ("a.PDF", "b.jpeg", "c.tar.gz", "d.pkg.tar.zst", "e.iso", "f", ".bashrc", "g.part")}
        self.assertEqual(k["a.PDF"], ds.KINDS[1][0])
        self.assertEqual(k["b.jpeg"], ds.KINDS[0][0])
        self.assertEqual(k["c.tar.gz"], ds.KINDS[2][0])
        self.assertEqual(k["d.pkg.tar.zst"], ds.KINDS[3][0])   # a package, not an archive
        self.assertEqual(k["e.iso"], ds.KINDS[3][0])
        self.assertIsNone(k["f"])
        self.assertIsNone(k["g.part"])                       # still downloading: stays

    def test_free_name(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(ds.free_name(d, "a.pdf"), "a.pdf")
            for n in ("a.pdf", "a (2).pdf", "README"):
                open(os.path.join(d, n), "w").close()
            self.assertEqual(ds.free_name(d, "a.pdf"), "a (3).pdf")
            self.assertEqual(ds.free_name(d, "README"), "README (2)")


class Themes(unittest.TestCase):
    GOOD = {"format": 1, "name": " Night ", "mode": "dark", "colours": "halo", "palette": {}, "wallpaper": "horizon"}

    def test_good(self):
        v = ts.valid(self.GOOD)
        self.assertIsInstance(v, dict)
        self.assertEqual(v["name"], "Night")

    def test_bad(self):
        for change in ({"format": 2}, {"name": ""}, {"name": "a\nb"}, {"mode": "dim"}, {"colours": "x"},
                       {"palette": {"accent": "red"}}, {"palette": {"other": "#ffffff"}},
                       {"colours": "wall"}, {"wallpaper": "../../.ssh/id_rsa"}, {"wallpaper": "wallpaper.svg"}):
            self.assertIsInstance(ts.valid(dict(self.GOOD, **change)), str, change)

    def test_slug(self):
        self.assertEqual(ts.slug("Deep Sea / v2!"), "deep-sea-v2")
        self.assertEqual(ts.slug("???"), "theme")


class Plugins(unittest.TestCase):
    def test_every_shipped_plugin_is_valid(self):
        root = os.path.join(HALO, "plugins")
        for d in sorted(os.listdir(root)):
            if os.path.isfile(os.path.join(root, d, "plugin.json")):
                m = pl.check(d, os.path.join(root, d))
                self.assertIsInstance(m, dict, f"{d}: {m}")

    def manifest(self, m, files=("Main.qml",)):
        d = tempfile.mkdtemp()
        for f in files:
            open(os.path.join(d, f), "w").close()
        with open(os.path.join(d, "plugin.json"), "w") as f:
            json.dump(m, f)
        return pl.check("test", d)

    def test_minimal_bar_module(self):
        m = self.manifest({"name": "Load", "bar": "Main.qml"})
        self.assertEqual(m["bar"]["zone"], "end")

    def test_refused(self):
        for bad in ({"name": ""}, {"name": "x"}, {"name": "x", "bar": "../Main.qml"}, {"name": "x", "bar": "Gone.qml"},
                    {"name": "x", "bar": "Main.qml", "keys": [{"desc": "d", "keys": "SUPER; rm", "run": "app"}]},
                    {"name": "x", "bar": "Main.qml", "keys": [{"desc": "d", "keys": "SUPER A", "run": "panel"}]},
                    {"name": "x", "bar": "Main.qml", "needs": [{"cmd": "a;b", "pkg": "p", "what": "w"}]}):
            self.assertIsInstance(self.manifest(bad), str, bad)


if __name__ == "__main__":
    unittest.main()
