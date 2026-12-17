"""The quest facts builder (tools/quest_facts.py): QuestieDB's tables read as
text, and the records it writes.

Run from the repo root: python3 tests/quest_facts_test.py
"""
import importlib.util
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("quest_facts", ROOT / "tools" / "quest_facts.py")
QF = importlib.util.module_from_spec(spec)
spec.loader.exec_module(QF)


class Reader(unittest.TestCase):
    def test_tables_keys_and_holes(self):
        t = QF.parse_lua('{"a\\"b",nil,{1,2.5,-3},[7]={[1]=nil},true, -- note\n 0x10}')
        self.assertEqual(t[1], 'a"b')
        self.assertNotIn(2, t, "nil leaves a hole, like Lua")
        self.assertEqual(t[3], {1: 1, 2: 2.5, 3: -3})
        self.assertEqual(t[7], {})
        self.assertEqual(t[4], True)
        self.assertEqual(t[5], 16)

    def test_names_that_arent_values_are_refused(self):
        with self.assertRaises(ValueError):
            QF.parse_lua("{os.exit()}")

    def test_long_strings(self):
        got = QF.long_strings('X.questData = [[return {\n[7] = {"Kobold Camp Cleanup"},\n}]]\nY.z = 1')
        self.assertEqual(got["questData"][7][1], "Kobold Camp Cleanup")


class Records(unittest.TestCase):
    def setUp(self):
        self.npcs = {6: {1: "Kobold Vermin", 6: 0}, 7: {1: "Boss", 6: 1}}
        self.a2m = {12: 1429}

    def test_objectives_and_links(self):
        qd = {1: "Test", 10: {1: {1: {1: 6}, 2: {1: 7}}, 3: {1: {1: 750}}, 4: {1: 72, 2: 3000}},
              9: {1: "Scout it", 2: {12: {1: {1: 40.5, 2: 82.25}}}},
              16: {1: 9, 2: 8}, 22: 13, 27: 40, 11: 500, 21: {1: 501}}
        rec = QF.quest_record(qd, self.npcs, self.a2m)
        self.assertEqual(rec["k"], [6, 7])
        self.assertEqual(rec["e"], [7], "the elite one")
        self.assertEqual(rec["i"], [750])
        self.assertEqual(rec["r"], [72, 3000])
        self.assertEqual(rec["t"], ("Scout it", 1429, 40.5, 82.25))
        self.assertEqual(rec["x"], [8, 9])
        self.assertEqual((rec["nx"], rec["bc"], rec["s"], rec["n"]), (13, 40, 500, [501]))
        line = QF.render_quest(5, rec)
        self.assertTrue(line.startswith(" [5]={k={6,7},"), line)
        self.assertIn('t={"Scout it",1429,40.5,82.25}', line)

    def test_item_counts_from_the_objective_text(self):
        items = {723: {1: "Goretusk Liver"}, 1941: {1: "Cask of Merlot"}, 1942: {1: "Bottle of Moonshine"},
                 814: {1: "Flask of Oil"}, 5: {1: "Murloc Fin"}}
        pie = {8: {1: "Salma Saldean needs 8 Goretusk livers to make a Goretusk Liver Pie."}, 10: {3: {1: {1: 723}}}}
        self.assertEqual(QF.item_counts(pie, self.npcs, {}, items), {723: 8}, "not the pie's 'a'")
        dry = {8: {1: "Barkeep Daniels needs a cask of Merlot and a bottle of Moonshine."},
               10: {3: {1: {1: 1941}, 2: {1: 1942}}}}
        self.assertEqual(QF.item_counts(dry, self.npcs, {}, items), {1941: 1, 1942: 1}, "'a' is one")
        oil = {8: {1: "Bring 5 Flasks of Oil to Captain Grayson."}, 10: {3: {1: {1: 814}}}}
        self.assertEqual(QF.item_counts(oil, self.npcs, {}, items), {814: 5}, "the plural")
        two = {8: {1: "Bring 8 Murloc Fins, then 10 Murloc Fins more."}, 10: {3: {1: {1: 5}}}}
        self.assertEqual(QF.item_counts(two, self.npcs, {}, items), {}, "two numbers: no count")
        none = {8: {1: "Find the fins."}, 10: {3: {1: {1: 5}}}}
        self.assertEqual(QF.item_counts(none, self.npcs, {}, items), {}, "no number: no count")
        rec = {"i": [723], "ic": {723: 8}}
        self.assertIn("ic={[723]=8}", QF.render_quest(22, rec))

    def test_nothing_documented(self):
        self.assertEqual(QF.quest_record({1: "Talk"}, self.npcs, self.a2m), {})

    def test_escorts_by_their_text(self):
        quests = {1: {8: {1: "Escort Corporal Keeshan back to Redridge."}},
                  2: {8: {1: "Kill 10 wolves."}},
                  3: {8: {1: "Protect the caravan during the attack."}, 23: 2}}
        self.assertEqual(QF.escort_ids(quests), [1])


class Reputation(unittest.TestCase):
    def setUp(self):
        self.npcs = {197: {1: "Marshal", 7: {12: {1: {1: 48, 2: 40}}}}}
        self.a2m = {12: 1429}

    def test_gains_losses_standings_side_and_giver(self):
        qd = {2: {1: {1: 197}}, 4: 30, 5: 35, 6: 1 | 4, 19: {1: 21, 2: 9000}, 20: {1: 21, 2: 20999}, 24: 1,
              26: {1: {1: 21, 2: 250}, 2: {1: 87, 2: -250}, 3: {1: 5, 2: 0}}}
        rec = QF.rep_record(qd, self.npcs, self.a2m)
        self.assertEqual(rec["r"], [21, 250, 87, -250], "a zero amount is left out; a loss stays negative")
        self.assertEqual(rec["mn"], [21, 6], "9000 points from Neutral is Honored")
        self.assertEqual(rec["mx"], [21, 7], "offered until Revered")
        self.assertEqual((rec["p"], rec["lv"], rec["rl"], rec["sd"]), (1, 35, 30, "A"))
        self.assertEqual(rec["g"], (1429, 48, 40))
        line = QF.render_rep(9, rec)
        self.assertTrue(line.startswith(" [9]={r={21,250,87,-250},mn={21,6},mx={21,7},p=1,lv=35,rl=30,sd=\"A\",g={1429,48,40}}"), line)

    def test_standings_sides_and_nothing(self):
        self.assertEqual([QF.standing_from_raw(v) for v in (-7000, -3000, 0, 2999, 3000, 42000)], [1, 3, 4, 4, 5, 8])
        self.assertEqual((QF.side_of(2 | 16), QF.side_of(1 | 2), QF.side_of(0), QF.side_of(1 << 32)), ("H", None, None, "A"))
        self.assertEqual(QF.rep_record({1: "Talk", 5: 10}, self.npcs, self.a2m), {}, "no reputation: no record")


class Build(unittest.TestCase):
    def test_a_small_database(self):
        quest = ('QuestieDB.questData = [[return {\n'
                 '[7] = {"Kobold Camp Cleanup",{{197}},{{197}},1,2,0,nil,{"Kill 10 Kobold Vermin."},nil,{{{6}},nil,{{750}}}},\n'
                 '}]]\n')
        npc = ('QuestieDB.npcData = [[return {\n'
               '[6] = {"Kobold Vermin",1,1,1,2,0,{[12]={{40,50}}},nil,12,nil,nil,nil,nil},\n'
               '[197] = {"Marshal McBride",1,1,10,10,0,{[12]={{48,40}}},nil,12,{7},{7},nil,"A"},\n'
               '}]]\n')
        obj = 'QuestieDB.objectData = [[return {\n}]]\n'
        item = 'QuestieDB.itemData = [[return {\n[750] = {"Tough Wolf Meat",{6},nil,nil},\n}]]\n'
        zones = 'ZoneDB.private.areaIdToUiMapId = [[return {\n[12] = 1429, -- Elwynn\n}]]\n'
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "data" / "Forever").mkdir(parents=True)
            (root / "support" / "Forever" / "Zones").mkdir(parents=True)
            (root / "data" / "Forever" / "foreverQuestDB.lua").write_text(quest)
            (root / "data" / "Forever" / "foreverNpcDB.lua").write_text(npc)
            (root / "data" / "Forever" / "foreverObjectDB.lua").write_text(obj)
            (root / "data" / "Forever" / "foreverItemDB.lua").write_text(item)
            (root / "support" / "Forever" / "Zones" / "areaIdToUiMapId.lua").write_text(zones)
            quests, npcs, objects, items, a2m = QF.load(root)
        self.assertEqual(a2m[12], 1429)
        rec = QF.quest_record(quests[7], npcs, a2m)
        self.assertEqual(rec, {"k": [6], "i": [750]})
        self.assertEqual(items[750][2], {1: 6})


if __name__ == "__main__":
    unittest.main()
