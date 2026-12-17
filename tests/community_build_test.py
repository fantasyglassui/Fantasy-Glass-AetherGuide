"""The Community guides library builder (site-src/community/build.py).

Run from the repo root: python3 tests/community_build_test.py
"""
import importlib.util
import pathlib
import shutil
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("community_build", ROOT / "site-src" / "community" / "build.py")
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)

FIXTURE = (ROOT / "tests" / "fixtures" / "community_route.txt").read_bytes().split(b"\n")
RAW, LUA_HASH = FIXTURE[0], FIXTURE[1].decode()


def rewrap(g):
    """A guide back to AG2 text (as the game writes it)."""
    body = B.encode(g)
    return b"AG2:" + B.checksum(body).encode() + b":" + body


class Codec(unittest.TestCase):
    def test_same_content_check_as_the_game(self):
        g = B.parse(RAW)
        self.assertEqual(B.content_hash(g), LUA_HASH, "tests/community_guides_test.lua checks the game side")

    def test_round_trip_is_byte_for_byte(self):
        body = RAW.split(b":", 2)[2]
        self.assertEqual(B.encode(B.decode(body)), body)

    def test_bad_texts_are_refused(self):
        for bad, why in ((b"hello", "Not an AG2"), (RAW[:-5], "check"), (RAW.replace(b"wolves", b"bears"), "check"),
                         (b"AG2:00000001:", "Truncated")):
            with self.assertRaises(B.RouteError) as cm:
                B.parse(bad)
            self.assertIn(why, str(cm.exception))
        with self.assertRaises(B.RouteError):
            B.parse(rewrap({"id": "x", "title": "x", "steps": {}}))
        with self.assertRaises(B.RouteError):
            B.parse(rewrap({"id": "a|b", "title": "x", "steps": {1.0: {"action": "TRAVEL"}}}))

    def test_entry(self):
        e = B.entry_for(RAW, "Wolves", "2026-12-01")
        self.assertEqual((e["id"], e["revision"], e["author"], e["levels"], e["steps"], e["quests"]),
                         ("community_fixture", 2, "Zoë the Wanderer", [5, 10], 2, 1))
        self.assertEqual(e["title"], "Goldshire loop: 100% wolves")
        g = B.parse(RAW)
        del g["publish"]
        with self.assertRaises(B.RouteError) as cm:
            B.entry_for(rewrap(g))
        self.assertIn("published", str(cm.exception))
        g = B.parse(RAW)
        g["steps"][1.0]["note"] = "changed"
        with self.assertRaises(B.RouteError) as cm:
            B.entry_for(rewrap(g))
        self.assertIn("changed after", str(cm.exception))


class Library(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.saved = {k: getattr(B, k) for k in ("ROOT", "DATA", "TEXTS", "OUT_DIR", "OUT", "LUA")}
        B.ROOT = self.tmp
        B.DATA = self.tmp / "guides.json"
        B.TEXTS = self.tmp / "texts"
        B.OUT_DIR = self.tmp / "site" / "community"
        B.OUT = B.OUT_DIR / "index.html"
        B.LUA = self.tmp / "CommunityLibrary.lua"
        B.DATA.write_text('{"about": "", "guides": []}\n')
        (self.tmp / "route.txt").write_bytes(RAW + b"\n")

    def tearDown(self):
        for k, v in self.saved.items():
            setattr(B, k, v)
        shutil.rmtree(self.tmp)

    def test_empty_library_is_friendly(self):
        B.build()
        page = B.OUT.read_text()
        self.assertIn("No guides here yet", page)
        self.assertIn("discord.gg", page)
        self.assertIn("E.CommunityLibrary = {\n}", B.LUA.read_text())
        B.build(check=True)

    def test_add_build_check_remove(self):
        B.add(self.tmp / "route.txt", "Wolves <b>fast</b>", "2026-12-01")
        with self.assertRaises(SystemExit):
            B.add(self.tmp / "route.txt")                       # twice
        with self.assertRaises(SystemExit):
            B.build(check=True)                                 # not built yet
        B.build()
        B.build(check=True)
        page = B.OUT.read_text()
        self.assertIn("Goldshire loop: 100% wolves", page)
        self.assertIn("&lt;b&gt;fast&lt;/b&gt;", page, "notes are escaped")
        self.assertIn("community_fixture-r2.txt", page)
        self.assertEqual((B.OUT_DIR / "community_fixture-r2.txt").read_bytes().strip(), RAW)
        lua = B.LUA.read_text()
        self.assertIn('id = "community_fixture", revision = 2, hash = "%s"' % LUA_HASH, lua)
        self.assertIn("Zo\\195\\171", lua, "non-ASCII as Lua escapes")
        # A hand edit of the list is caught.
        B.DATA.write_text(B.DATA.read_text().replace('"revision": 2', '"revision": 3'))
        with self.assertRaises(SystemExit):
            B.load()
        B.DATA.write_text(B.DATA.read_text().replace('"revision": 3', '"revision": 2'))
        B.remove("community_fixture")
        B.build()
        self.assertFalse((B.OUT_DIR / "community_fixture-r2.txt").exists(), "its text is gone")
        self.assertIn("No guides here yet", B.OUT.read_text())
        with self.assertRaises(SystemExit):
            B.remove("community_fixture")

    def test_only_the_latest_revision_is_shown(self):
        B.add(self.tmp / "route.txt", "", "2026-12-01")
        g = B.parse(RAW)
        g["publish"]["revision"] = 3.0
        g["steps"][1.0]["note"] = "Newer"
        g["publish"]["hash"] = B.content_hash(g)
        (self.tmp / "r3.txt").write_bytes(rewrap(g))
        B.add(self.tmp / "r3.txt", "", "2026-12-02")
        B.build()
        page = B.OUT.read_text()
        self.assertIn("revision 3", page)
        self.assertNotIn("community_fixture-r2.txt", page)
        self.assertEqual(B.LUA.read_text().count('id = "community_fixture"'), 2, "the game knows both revisions")

    def test_author_attribution_goes_on_the_page(self):
        """9.0 (9292): the author's own credit, sharing wish and terms, and earlier authors."""
        g = B.parse(RAW)
        g["publish"]["attribution"] = {"sharing": "ask", "terms": "Ask me <first>", "credit": "Thanks|all",
                                       "upstream": {1.0: {"id": "wolf_run", "author": "Max", "sharing": "free"}}}
        (self.tmp / "attr.txt").write_bytes(rewrap(g))
        e = B.add(self.tmp / "attr.txt", "", "2026-12-01")
        self.assertEqual(e["attribution"]["sharing"], "ask")
        self.assertEqual(e["attribution"]["credit"], "Thanks all", "no escape codes")
        self.assertEqual(e["attribution"]["upstream"], [{"id": "wolf_run", "author": "Max", "sharing": "free"}])
        B.build()
        B.build(check=True)
        page = B.OUT.read_text()
        self.assertIn("Ask its author before you share it again.", page)
        self.assertIn("Terms: Ask me &lt;first&gt;", page)
        self.assertIn("Based on wolf_run by Max. Anyone may share and change it.", page)

    def test_a_route_kept_under_its_own_id_checks_as_first_shared(self):
        """9.0 (9299): the same content check as StudioPublish's SP.ContentHash."""
        g = B.parse(RAW)
        g["source"] = {"id": g["id"], "author": "Zoe"}
        g["id"] = "community:zoe:" + g["id"]
        self.assertEqual(B.content_hash(g), LUA_HASH)


if __name__ == "__main__":
    result = unittest.main(exit=False, verbosity=1).result
    sys.exit(0 if result.wasSuccessful() else 1)
