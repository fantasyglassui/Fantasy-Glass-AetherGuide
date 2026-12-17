"""9.0 (9130): the regression bisect manifest (tools/bisect_manifest.py).

A failing test is matched to the add-on files it loads that changed between
two builds, the ones it names first, plus guides whose content changed and,
with git, the commits that touched each file.
Run from the repo root: python3 tests/bisect_manifest_test.py
"""
import importlib.util
import json
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("bisect_manifest", ROOT / "tools" / "bisect_manifest.py")
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)


def write(root, rel, text):
    p = root / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")


class Bisect(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        r = self.root
        write(r, "AetherGuide.toc", "## Interface: 16001\nRegistry.lua\nCore.lua\nTrail.lua\nOther.lua\n")
        for f in ("Registry.lua", "Core.lua", "Trail.lua", "Other.lua"):
            write(r, f, f"-- {f}\n")
        write(r, "tests/harness.lua", 'local files = { "Registry.lua", "Core.lua" }\n')
        write(r, "tests/trail_test.lua", 'local H = dofile("tests/harness.lua")({ "Trail.lua" })\n')
        write(r, "tests/whole_test.lua", 'local UI = dofile("tests/uistub.lua")\nUI.loadAddon(UI.tocFiles())\n')
        write(r, "tests/uistub.lua", "-- stub\n")

    def tearDown(self):
        self.tmp.cleanup()

    def test_each_test_lists_the_files_it_loads(self):
        m = B.build(self.root)
        self.assertEqual(m["tests"]["tests/trail_test.lua"]["named"], ["Trail.lua"])
        self.assertEqual(m["tests"]["tests/trail_test.lua"]["inherited"], ["Registry.lua", "Core.lua"])
        self.assertIn("Other.lua", m["tests"]["tests/whole_test.lua"]["inherited"], "a test that loads the whole TOC")
        self.assertNotIn("Other.lua", m["tests"]["tests/trail_test.lua"]["inherited"])

    def test_a_failure_points_at_the_changed_files_the_test_loads(self):
        old = B.build(self.root)
        write(self.root, "Trail.lua", "-- changed\n")
        write(self.root, "Core.lua", "-- changed\n")
        write(self.root, "Other.lua", "-- changed\n")
        new = B.build(self.root)
        r = B.suspects(old, new, ["tests/trail_test.lua"])["tests/trail_test.lua"]
        self.assertEqual(r["named"], ["Trail.lua"], "the file the test names comes first")
        self.assertEqual(r["inherited"], ["Core.lua"], "then the harness's changed file; Other.lua isn't loaded")
        self.assertFalse(r["test"], "the test itself didn't change")

    def test_content_hashes_name_changed_guides(self):
        c1 = self.root / "c1.json"
        c2 = self.root / "c2.json"
        c1.write_text(json.dumps({"guides": {"g1": {"hash": "a"}, "g2": {"hash": "b"}}}))
        c2.write_text(json.dumps({"guides": {"g1": {"hash": "a"}, "g2": {"hash": "c"}, "g3": {"hash": "d"}}}))
        old, new = B.build(self.root, c1), B.build(self.root, c2)
        r = B.suspects(old, new, ["tests/whole_test.lua"])["tests/whole_test.lua"]
        self.assertEqual(r["guides"], ["g2", "g3"])

    def test_git_names_the_commits_that_touched_a_suspect(self):
        def git(*a):
            subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *a], cwd=self.root, check=True,
                           capture_output=True)
        git("init", "-q")
        git("add", "-A")
        git("commit", "-q", "-m", "base")
        write(self.root, "Trail.lua", "-- broken\n")
        git("commit", "-qam", "Trail: the change that broke it")
        found = B.commits(["Trail.lua"], "HEAD~1..HEAD", self.root)
        self.assertEqual(len(found["Trail.lua"]), 1)
        self.assertIn("the change that broke it", found["Trail.lua"][0])

    def test_the_real_repo(self):
        m = B.build(ROOT)
        self.assertGreater(len(m["tests"]), 300)
        self.assertIn("Resilience.lua", m["tests"]["tests/redaction_preview_test.lua"]["named"])
        self.assertIn("Foundation.lua", m["tests"]["tests/redaction_preview_test.lua"]["inherited"])


if __name__ == "__main__":
    unittest.main()
