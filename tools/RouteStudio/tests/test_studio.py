import unittest,copy,tempfile,json,os
from pathlib import Path
from studio.engine import XP,Player,World,Studio,point,coords
from studio.worldtools import terrain_graph,extract_candidates,import_enemies_csv
from studio.versioning import snapshot,verify,diff
from studio.editor import RecipeEditor
from studio.cli import build
from generate import database,validate
from routeio import read_json,read_guides
ROOT=Path(__file__).resolve().parents[1]; E=ROOT/'examples'
class StudioTests(unittest.TestCase):
    def setUp(self):
        self.data=read_json(E/'studio-world.json');self.world=World(self.data);self.db,_=database(E/'synthetic-db.json');self.plan=read_json(E/'studio-plan.json');self.maps=read_json(E/'synthetic-maps.json');self.a=self.world.nodes['hub'];self.b=self.world.nodes['objective'];self.c=self.world.nodes['scout']
    def run_plan(self,**kw):return Studio(self.db,{**self.plan,**kw},self.maps,self.world).run()
    def test_xp_table(self):self.assertEqual(sum(XP),4084700);self.assertEqual(XP[59],209800)
    def test_full_curve(self):
        p=Player();p.award(4084700);self.assertEqual(p.level,60);self.assertEqual(p.xp,0);self.assertEqual(len(p.history),59);self.assertEqual(p.remaining(),0)
    def test_rested_only_kills(self):
        p=Player(rested=200);p.award(100);self.assertEqual(p.rested,200);p.award(100,'kill');self.assertEqual(p.xp,300);self.assertEqual(p.rested,100)
    def test_partial_level(self):
        p=Player(59,100);self.assertEqual(p.remaining(),209700);p.award(999999);self.assertEqual(p.gained,209700)
    def test_invalid_player(self):
        with self.assertRaises(ValueError):Player(12,99999)
    def test_hazard_detour(self):
        t,path,_=self.world.path(self.a,self.b,12,hardcore=True);self.assertEqual([e['to'] for e in path],['bend','objective']);self.assertAlmostEqual(t,160)
    def test_no_unknown_connector(self):self.assertIsNone(self.world.path((123456,11,11),self.b,12,hardcore=True))
    def test_flight_unlock(self):
        self.assertNotEqual(self.world.path(self.a,self.c,12)[0],30);self.assertEqual(self.world.path(self.a,self.c,12,known=['hub','scout'])[0],30)
    def test_ship_wait(self):self.assertEqual(self.world.path(self.c,self.world.nodes['port'],12)[0],150)
    def test_hearth(self):
        t,path,used=self.world.path(self.c,self.a,12,home='hub',hearth_ready=True);self.assertTrue(used);self.assertEqual(t,10);self.assertEqual(path[0]['mode'],'hearth');self.assertFalse(self.world.path(self.c,self.a,12,home='hub',hearth_ready=True,hardcore=True)[2])
    def test_terrain(self):
        w=World(terrain_graph(read_json(E/'studio-terrain-grid.json')));t,path,_=w.path((123456,10,10),(123456,20,10));self.assertEqual(len(path),4);self.assertGreater(t,4*250/7)
    def test_unreviewed_edge(self):
        self.data['edges'][1]['reviewed']=False;w=World(self.data);self.assertIsNone(w.path(self.a,self.b,12,hardcore=True))
    def test_enemy(self):
        self.assertTrue(self.world.safe_quest(900001,12,2));self.assertFalse(self.world.safe_quest(900001,9,2));self.assertFalse(self.world.safe_quest(900002,60,2))
    def test_elite(self):
        self.data['enemies'][0]['elite']=True;self.assertFalse(World(self.data).safe_quest(900001,60,2))
    def test_plan_dependencies(self):
        r=self.run_plan();ids=[e['questId'] for e in r['events'] if e['kind']=='quest'];self.assertLess(ids.index(900001),ids.index(900002));self.assertNotIn(900004,ids);self.assertIn(900008,r['blocked']);self.assertIn(900009,r['blocked']);self.assertIn(900003,r['blocked']);validate(r['guide'])
    def test_dynamic_level_gate(self):
        r=self.run_plan(startLevel=1,startXP=0);self.assertIsNone(r['guide']);self.assertEqual(r['level'],1)
    def test_unverified_estimate(self):self.assertGreater(self.run_plan()['unverifiedTravelLegs'],0)
    def test_hardcore(self):
        p=read_json(E/'hardcore-plan.json');p.update(startLevel=12,targetLevel=20,start={'zoneMapId':123456,'x':10,'y':10});r=Studio(self.db,p,self.maps,self.world).run();self.assertEqual(r['completedQuestIds'],[900001]);self.assertEqual(r['unverifiedTravelLegs'],0)
    def test_hardcore_unknown(self):
        p=read_json(E/'hardcore-plan.json');p.update(startLevel=12,targetLevel=20,start={'zoneMapId':123456,'x':11,'y':11});r=Studio(self.db,p,self.maps,self.world).run();self.assertIsNone(r['guide']);self.assertIn('no reviewed travel',r['blocked'][900001])
    def test_compare(self):
        s=Studio(self.db,self.plan,self.maps,self.world);a=s.compare();self.assertEqual(len(a),4);self.assertEqual(a,s.compare());self.assertEqual({x['strategy'] for x in a},{'xp','nearest','hub','level'})
    def test_full_1_60_pipeline(self):
        r=self.run_plan(startLevel=1,startXP=0,targetLevel=60,questIds=[],grind={'reviewed':True,**coords(self.a),'xpPerHour':20000});self.assertEqual(r['level'],60);self.assertEqual(r['xpEarned'],4084700);self.assertEqual(len(r['levelMilestones']),59);self.assertEqual(len(r['guide']['steps']),59)
    def test_full_quest_chain(self):
        db,_=database(E/'studio-full-curve-db.json');p=read_json(E/'studio-full-curve-plan.json');r=Studio(db,p,self.maps,self.world).run();self.assertEqual(r['level'],60);self.assertEqual(len(r['completedQuestIds']),59);self.assertEqual(r['xpEarned'],4084700);self.assertEqual(len(r['guide']['steps']),118);self.assertEqual(r['unverifiedTravelLegs'],0)
    def test_enemy_import_fails_closed(self):
        w=World(import_enemies_csv(E/'studio-enemies.csv',self.data,'synthetic'));self.assertEqual(len(w.enemies),2);self.assertFalse(w.safe_quest(900001,60,2));self.assertTrue(w.enemies[800002]['elite'])
    def test_strategy_changes_order(self):
        db=copy.deepcopy(self.db);p=copy.deepcopy(self.plan);p['questIds']=[900001,900005];p['targetLevel']=60;p['vendorEverySeconds']=0;p['trainingEveryLevels']=0;p['overrides']['900001']['questXP']=100000;p['overrides']['900005']={'deliveryConfirmed':True,'questXP':100,'seconds':120,'steps':[{'action':'ACCEPT',**coords(self.world.nodes['trainer']),'note':'Synthetic trainer'},{'action':'TURNIN',**coords(self.world.nodes['trainer']),'note':'Synthetic trainer'}]};s=Studio(db,p,self.maps,self.world)
        a=s.run('xp');b=s.run('nearest');self.assertNotEqual([e['questId'] for e in a['events'] if e['kind']=='quest'],[e['questId'] for e in b['events'] if e['kind']=='quest'])
    def test_no_fake_grind(self):
        r=self.run_plan(startLevel=1,startXP=0,targetLevel=60,questIds=[],grind={'reviewed':False,**coords(self.a),'xpPerHour':20000});self.assertIsNone(r['guide']);self.assertEqual(r['level'],1)
    def test_services(self):
        r=self.run_plan(questIds=[900001,900002],startXP=9500);kinds=[e['kind'] for e in r['events']];self.assertIn('vendor',kinds);self.assertIn('trainer',kinds)
    def test_editor(self):
        g=self.run_plan()['guide'];m=RecipeEditor({'schema':1,'files':{'draft.lua':[g]}});q=m.guides()[0][1];old=copy.deepcopy(q['steps'][0]);new={**old,'note':'Edited note'};m.replace(q,0,new);self.assertEqual(q['steps'][0],new)
        with self.assertRaises(ValueError):m.replace(q,0,{**new,'action':'INVALID'})
        self.assertEqual(q['steps'][0],new)
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'new.json';m.save(path);m.compile(Path(d)/'out');self.assertEqual(read_guides((Path(d)/'out/draft.lua').read_text(encoding='utf-8')),[q]);
            with self.assertRaises(FileExistsError):m.save(path)
    def test_snapshots(self):
        with tempfile.TemporaryDirectory() as d:
            a=snapshot(E/'synthetic-db.json',d,'synthetic');self.assertEqual(verify(a)['records'],9);self.assertEqual(a,snapshot(E/'synthetic-db.json',d,'synthetic'))
            q=read_json(E/'synthetic-db.json');q[0]['xp']=9999;b=Path(d)/'new.json';b.write_text(json.dumps(q));self.assertEqual(diff(a/'quests.json',b)['changed'],[{'questId':900001,'fields':['xp']}]);c=snapshot(b,d,'update');self.assertNotEqual(a,c);(c/'quests.json').write_text('[]');
            with self.assertRaises(ValueError):verify(c)
    def test_build(self):
        with tempfile.TemporaryDirectory() as d:
            out=Path(d)/'out';r=build(E/'synthetic-db.json',E/'studio-plan.json',E/'synthetic-maps.json',E/'studio-world.json',out);self.assertEqual(len(r),4);self.assertTrue((out/'xp/lua/Generated.lua').is_file());self.assertTrue((out/'inputs.json').is_file())
            with self.assertRaises(FileExistsError):build(E/'synthetic-db.json',E/'studio-plan.json',E/'synthetic-maps.json',E/'studio-world.json',out)
    def test_candidate_extraction(self):
        j=extract_candidates(read_json(ROOT/'recipes/dev3-routes.json'));self.assertGreater(len(j['serviceAndTravelCandidates']),800);self.assertGreater(len(j['questRiskCandidates']),400);self.assertTrue(all(not x['reviewed'] for x in j['serviceAndTravelCandidates']))
if __name__=='__main__':unittest.main()
