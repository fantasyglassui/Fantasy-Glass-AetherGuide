"""9.0 (9288, 9290): data pack dependency manifests (tools/pack_requires.py)
and the external tool interchange format (tools/interchange.lua with the
schemas in docs/schemas/).

Run from the repo root: python3 tests/interchange_test.py
"""
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

import jsonschema

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import pack_requires  # noqa: E402

GUIDE_FILE = r'''
AetherGuide:RegisterGuide({
    id = "interchange_tour", title = "Interchange tour", faction = "Both", minLevel = 1, maxLevel = 10,
    category = "Add-ons",
    steps = {
        { action = "TRAVEL", zoneMapId = 1429, x = 41.2, y = 66.0, note = "Walk to the lake.", stepId = "lake" },
        { action = "ACCEPT", questId = 783, zoneMapId = 1429, x = 48.17, y = 42.94, note = "Accept \"A Threat\".\nSecond line.", stepId = "q783",
          class = { "WARRIOR", "MAGE" }, pre = { 1, 2 }, preNeed = 1, x_custom = { 1, 0.1, "three", true } },
        { action = "TURNIN", questId = 783, zoneMapId = 1429, x = 0.000123456789, y = 99.99999999999, note = "Hand it in." },
    },
})
'''


def lua(*args, stdin=None):
    return subprocess.run(["lua5.1", *args], cwd=ROOT, capture_output=True, text=True, input=stdin)


def schema(name):
    return json.loads((ROOT / "docs" / "schemas" / name).read_text(encoding="utf-8"))


class Interchange(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, text):
        p = self.dir / name
        p.write_text(text, encoding="utf-8")
        return str(p)

    def test_9290_the_schemas_are_valid_versioned_json_schema(self):
        for name, fmt in (("guide-v1.schema.json", "aetherguide.guide"), ("evidence-v1.schema.json", "aetherguide.evidence")):
            s = schema(name)
            jsonschema.Draft202012Validator.check_schema(s)
            self.assertEqual(s["properties"]["format"]["const"], fmt)
            self.assertEqual(s["properties"]["version"]["const"], 1)

    def test_9290_the_step_actions_are_the_guide_formats(self):
        src = (ROOT / "GuideFormat.lua").read_text(encoding="utf-8")
        actions = src.split("GF.ACTIONS = {")[1].split("}")[0]
        listed = set(schema("guide-v1.schema.json")["$defs"]["step"]["properties"]["action"]["enum"])
        self.assertEqual(listed, {a.strip().strip('"') for a in actions.replace("\n", "").split(",") if a.strip()})

    def test_9290_a_guide_file_becomes_a_document_that_passes_the_schema_and_comes_back_the_same(self):
        path = self.write("tour.lua", GUIDE_FILE)
        out = lua("tools/interchange.lua", "guide", path)
        self.assertEqual(out.returncode, 0, out.stderr)
        doc = json.loads(out.stdout)
        jsonschema.validate(doc, schema("guide-v1.schema.json"))
        self.assertEqual(doc["guides"][0]["steps"][1]["stepId"], "q783")
        self.assertEqual(doc["guides"][0]["steps"][2]["x"], 0.000123456789)
        # The document back into share text: the same text the checker gives for the file.
        back = lua("tools/interchange.lua", "to-ag2", self.write("tour.json", out.stdout))
        self.assertEqual(back.returncode, 0, back.stderr)
        direct = lua("tools/validate_guide.lua", "--ag2", path)
        self.assertEqual(direct.returncode, 0, direct.stderr)
        self.assertEqual(back.stdout, direct.stdout)
        self.assertTrue(back.stdout.startswith("AG2:"))
        # Share text in gives the same document.
        again = lua("tools/interchange.lua", "guide", self.write("tour.txt", direct.stdout))
        self.assertEqual(json.loads(again.stdout), doc)

    def test_9290_an_application_can_write_a_document_and_bad_guides_are_left_out(self):
        doc = {"format": "aetherguide.guide", "version": 1, "guides": [
            {"id": "app_made", "title": "Made elsewhere", "steps": [{"action": "TRAVEL", "zoneMapId": 1429, "x": 10, "y": 20}]},
            {"id": "broken", "title": "Broken", "steps": [{"action": "DANCE", "zoneMapId": 1429, "x": 10, "y": 20}]},
        ]}
        out = lua("tools/interchange.lua", "to-ag2", self.write("app.json", json.dumps(doc)))
        self.assertEqual(out.returncode, 1)
        self.assertEqual(len(out.stdout.strip().splitlines()), 1)
        self.assertIn("broken", out.stderr)
        wrong = lua("tools/interchange.lua", "to-ag2", self.write("v2.json", json.dumps(dict(doc, version=2))))
        self.assertEqual(wrong.returncode, 2)
        self.assertIn("version 2", wrong.stderr)

    def test_9290_evidence_exports_become_a_document_that_passes_the_schema(self):
        make = r'''
            local GR = dofile("tools/reliability_stub.lua")(".")
            print("AetherGuide issue reports v1")
            print(GR.ExportLine({ guide = "forever_alliance_1", step = 12, sid = "ACCEPT:q783#1", reason = "place", build = "16001",
                version = "9.0.0", map = 1429, x = 48.2, y = 42.9, level = 7, class = "MAGE", race = "Human", faction = "Alliance",
                questId = 783, action = "ACCEPT", why = "The giver stands elsewhere", fixture = { level = 7, quests = { [783] = "open" } } }, {}))
        '''
        export = lua("-e", make)
        self.assertEqual(export.returncode, 0, export.stderr)
        out = lua("tools/interchange.lua", "evidence", self.write("export.txt", export.stdout))
        self.assertEqual(out.returncode, 0, out.stderr)
        doc = json.loads(out.stdout)
        jsonschema.validate(doc, schema("evidence-v1.schema.json"))
        r = doc["reports"][0]
        self.assertEqual((r["guide"], r["sid"], r["map"], r["sev"]), ("forever_alliance_1", "ACCEPT:q783#1", 1429, 2))

    def test_9290_the_api_doc_publishes_the_format(self):
        doc = (ROOT / "docs" / "API.md").read_text(encoding="utf-8")
        section = doc.split("\n## Interchange\n")[1].split("\n## ")[0]
        for word in ("docs/schemas/guide-v1.schema.json", "docs/schemas/evidence-v1.schema.json", "tools/interchange.lua", "version"):
            self.assertIn(word, section)


class PackRequires(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def pack(self, name, *lines):
        d = self.root / name
        d.mkdir()
        (d / (name + ".toc")).write_text("## Interface: 16001\n## Title: %s\n%s\nData.lua\n" % (name, "\n".join(lines)), encoding="utf-8")

    def test_9288_requirements_are_read_like_the_game_reads_them(self):
        self.assertEqual(pack_requires.parse_requires("AetherGuide_NPC>=2, AetherGuide_QuestNames"),
                         [("AetherGuide_NPC", 2), ("AetherGuide_QuestNames", 0)])
        with self.assertRaises(ValueError):
            pack_requires.parse_requires("AetherGuide_NPC>2")

    def test_9288_incompatible_combinations_are_rejected(self):
        self.pack("AetherGuide_NPC", "## X-AetherGuide-Revision: 1")
        self.pack("AetherGuide_Rewards", "## X-AetherGuide-Revision: 2", "## X-AetherGuide-Requires: AetherGuide_NPC>=2, AetherGuide_Gone")
        self.pack("AetherGuide_Risk", "## X-AetherGuide-Requires: AetherGuide_NPC>=1")
        found = pack_requires.packs([self.root])
        bad = pack_requires.problems(found)
        self.assertEqual(len(bad), 2)
        self.assertIn("AetherGuide_Rewards needs AetherGuide_NPC revision 2 or later; it is revision 1", bad)
        self.assertIn("AetherGuide_Rewards needs AetherGuide_Gone, which is not installed", bad)
        self.assertEqual(pack_requires.main(["--root", str(self.root)]), 1)

    def test_9288_the_shipped_packs_fit_together(self):
        self.assertEqual(pack_requires.main([]), 0)


if __name__ == "__main__":
    unittest.main()
