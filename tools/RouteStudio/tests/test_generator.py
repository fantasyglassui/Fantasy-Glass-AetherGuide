import unittest, tempfile, copy, json, os
from pathlib import Path
from generate import *
from routeio import lua, read_guides, extract
ROOT=Path(__file__).resolve().parents[1]
class GeneratorTests(unittest.TestCase):
    def setUp(self):
        self.db,_=database(ROOT/'examples/synthetic-db.json');self.p=read_json(ROOT/'examples/synthetic-plan.json');self.maps=read_json(ROOT/'examples/synthetic-maps.json')
    def plan(self,**kw):return plan_route(self.db,{**self.p,**kw},self.maps)
    def test_order_and_capacity(self):
        g,report=self.plan();done=set();active=set()
        for s in g['steps']:
            q=s['questId'];act=s['action']
            if act=='ACCEPT':
                self.assertGreaterEqual(len(set(s.get('pre',[]))&done),s.get('preNeed',0));active.add(q);self.assertLessEqual(len(active),2)
            elif act=='COMPLETE':self.assertIn(q,active)
            elif act=='TURNIN':active.remove(q);done.add(q)
        self.assertEqual(done,{900001,900002,900005});self.assertFalse(active)
    def test_deterministic(self):self.assertEqual(self.plan(),self.plan())
    def test_cycle_and_missing(self):
        g,r=self.plan();blocked={i['questId'] for i in r if i['status']=='BLOCKED_PREREQUISITES'};self.assertEqual(blocked,{900003,900008,900009})
    def test_faction_and_class(self):
        g,_=self.plan(**{'class':'MAGE'});self.assertEqual({s['questId'] for s in g['steps']},{900001,900002})
        self.assertNotIn(900004,discover(self.db,self.p))
    def test_external_prerequisite(self):
        g,_=self.plan(completedQuestIds=[900001]);self.assertIn(900002,{s['questId'] for s in g['steps']});self.assertNotIn(900001,{s['questId'] for s in g['steps']})
    def test_alternative_prerequisite(self):
        p=copy.deepcopy(self.p);p['overrides']['900002']['pre']=[900001,999999];p['overrides']['900002']['preNeed']=1
        g,_=plan_route(self.db,p,self.maps);self.assertIn(900002,{s['questId'] for s in g['steps']})
    def test_missing_end_dynamic(self):
        g,_=self.plan();s=next(s for s in g['steps'] if s['questId']==900005 and s['action']=='TURNIN');self.assertTrue(s['gameWaypoint']);self.assertNotIn('x',s)
    def test_known_spawn_not_centroid(self):
        g,_=self.plan();s=next(s for s in g['steps'] if s['questId']==900001 and s['action']=='COMPLETE');self.assertIn([s['x'],s['y']],self.db[900001]['objs'][0]['a'])
    def test_unknown_pickup(self):self.assertNotIn(900006,{s['questId'] for s in self.plan()[0]['steps']})
    def test_delivery_explicit(self):self.assertFalse(any(s['action']=='COMPLETE' and s['questId']==900002 for s in self.plan()[0]['steps']))
    def test_missing_objectives_not_delivery(self):
        g,_=self.plan(overrides={});self.assertTrue(any(s['action']=='COMPLETE' and s['questId']==900002 for s in g['steps']))
    def test_hardcore_review_required(self):
        self.assertIsNone(self.plan(family='hardcore')[0]);g,r=plan_route(self.db,read_json(ROOT/'examples/hardcore-plan.json'),self.maps);self.assertEqual({s['questId'] for s in g['steps']},{900001});self.assertTrue(all('warn' in s for s in g['steps']))
    def test_dungeon_review_required(self):self.assertIsNone(self.plan(family='dungeon')[0])
    def test_exclusion(self):
        p=copy.deepcopy(self.p);p['overrides']['900001']={'excl':[900002]};g,_=plan_route(self.db,p,self.maps);self.assertNotIn(900002,{s['questId'] for s in g['steps']})
    def test_wrong_race(self):
        p=copy.deepcopy(self.p);p['overrides']['900001']={'race':['Dwarf']};g,_=plan_route(self.db,p,self.maps);self.assertNotIn(900001,{s['questId'] for s in g['steps']});self.assertNotIn(900002,{s['questId'] for s in g['steps']})
    def test_unknown_map(self):self.assertIsNone(plan_route(self.db,self.p,{})[0])
    def test_serialization_escaping(self):
        g,_=self.plan();g['title']='A "quoted" title\nwith café and \\';g['steps'][0]['note']='test\t"x"\\';self.assertEqual(read_guides(render([g])),[g])
    def test_reject_executable_recipe(self):
        with self.assertRaises(ValueError):read_guides('AetherGuide:RegisterGuide({ id = os.execute("x") })')
    def test_invalid_coordinate(self):
        g,_=self.plan();g['steps'][0]['x']=101
        with self.assertRaises(ValueError):validate(g)
    def test_duplicate_step(self):
        g,_=self.plan();g['steps'][1]['stepId']=g['steps'][0]['stepId']
        with self.assertRaises(ValueError):validate(g)
    def test_safe_output(self):
        g,_=self.plan()
        with tempfile.TemporaryDirectory() as t:
            with self.assertRaises(ValueError):compile_recipes({'../escape.lua':[g]},Path(t)/'out')
            p=Path(t)/'out';compile_recipes({'demo.lua':[g]},p)
            with self.assertRaises(FileExistsError):compile_recipes({'demo.lua':[g]},p)
    def test_baseline_roundtrip(self):
        files=read_json(ROOT/'recipes/dev3-routes.json')['files'];self.assertEqual(sum(map(len,files.values())),112);self.assertEqual(sum(len(g['steps']) for gs in files.values() for g in gs),29160)
        with tempfile.TemporaryDirectory() as t:
            r=compile_recipes(files,Path(t)/'out');self.assertEqual(r['external_guide_links'],[])
    def test_stable_ids(self):
        a,_=self.plan();b,_=self.plan(start={'zoneMapId':123456,'x':80,'y':80});self.assertEqual({s['stepId'] for s in a['steps']},{s['stepId'] for s in b['steps']})
    def test_inventory(self):
        g,_=self.plan()
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/'steps.tsv';inventory({'demo.lua':[g]},path)
            with path.open(newline='',encoding='utf-8') as f:rows=list(csv.DictReader(f,delimiter='\t'))
            self.assertEqual(len(rows),len(g['steps']));self.assertEqual(rows[0]['guide_id'],g['id'])
    def test_maps(self):
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/'map.tsv';out=Path(t)/'maps.json';path.write_text('mapId\tmapName\n1436\tWestfall\n',encoding='utf-8');maps_from_capture([path],out);self.assertEqual(read_json(out),{'Westfall':1436})
if __name__=='__main__':unittest.main()
