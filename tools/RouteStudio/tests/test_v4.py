import unittest,tempfile,json,gzip,copy,math
from pathlib import Path
from studio.terrain_ref import decode,compile_zone,Terrain,b64
from studio.engine import World,XP
from forever_v4 import correct,resolve_draft_endpoints,optimize,observations,score_route
from reference_advice import flights
from travel_observations import export

class V4(unittest.TestCase):
    def terrain(self,d,encoded='P4'):
        z=compile_zone(decode(encoded,2),2,[0,0,1000,1000]);z['grid']=2
        p=Path(d);(p/'manifest.json').write_text(json.dumps({'maps':[{'mapId':1}]}),encoding='utf-8')
        with gzip.open(p/'1.json.gz','wt',encoding='utf-8') as f:json.dump(z,f)
        return Terrain(p)
    def test_decode_and_reciprocal_edges(self):
        z=compile_zone(decode('P4',2),2,[0,0,1000,1000]);self.assertEqual(len(z['nodes']),4);self.assertEqual(sum(len(x[4]) for x in z['nodes'].values()),12);self.assertEqual(b64('P//'),65535)
    def test_reject_malformed(self):
        for s in ['P5','P3','{1AAA AAA0}','X4']:
            with self.assertRaises(ValueError):decode(s,2)
    def test_graph_cost_and_missing(self):
        with tempfile.TemporaryDirectory() as d:
            t=self.terrain(d);v,k=t.distance((1,10,10),(1,80,80));self.assertGreater(v,0);self.assertEqual(k,'terrain_reference');self.assertEqual(t.distance((1,10,10),(2,10,10))[1],'cross_map_unverified')
    def test_reference_route_chain(self):
        with tempfile.TemporaryDirectory() as d:
            t=self.terrain(d);r=t.route((1,10,10),(1,80,80));self.assertFalse(r["reviewed"]);self.assertEqual(r["regionIds"][0],1);self.assertEqual(r["regionIds"][-1],13);self.assertIsNone(t.route((1,10,10),(2,80,80)))
    def test_water_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            t=self.terrain(d,'P1Q3');self.assertIsNone(t.locate((1,90,10)));self.assertEqual(t.distance((1,10,10),(1,90,10))[1],'endpoint_unresolved')
    def test_reference_never_promoted(self):
        w=World({'referenceQuestRisks':[{'questId':1,'reviewed':False,'risk':'unknown'}],'referenceServices':[{'kind':'trainer','zoneMapId':1,'faction':'Alliance','classCandidate':'MAGE'}]});self.assertIsNotNone(w.reference_risk(1));self.assertFalse(w.safe_quest(1,60,2));self.assertEqual(w.reference_service_candidates((1,10,10),'trainer','Alliance','MAGE')[0]['kind'],'trainer');self.assertFalse(w.reference_service_candidates((1,10,10),'trainer','Alliance','WARRIOR'))
    def test_level_and_coordinate_correction(self):
        s={'action':'ACCEPT','questId':1,'zoneMapId':1,'x':10,'y':10,'minLevel':2,'note':'Accept from NPC Example'};r={'files':{'x.lua':[{'id':'g','faction':'Alliance','steps':[s]}]}};q={1:{'id':1,'req':4,'side':'A','start':{'n':'NPC Example','id':9,'t':'npc','z':'Zone','x':25,'y':25}}};n={'enemies':[{'id':9,'name':'NPC Example','spawns':[{'zoneMapId':1,'x':25,'y':25}]}]};find=[{'guide_id':'g','step':'1','quest_id':'1','status':x} for x in ('LEVEL_BELOW_REFERENCE','REFERENCE_COORDINATE_REVIEW')];out,changes,_=correct(r,q,{'Zone':1},n,find);self.assertEqual(len(changes),2);self.assertEqual(out['files']['x.lua'][0]['steps'][0]['x'],25);self.assertEqual(s['x'],10)
        q[1]['side']='H';self.assertFalse(correct(r,q,{'Zone':1},n,find)[1])
    def test_unique_turnin_only(self):
        steps=[{'action':'TURNIN','questId':1,'gameWaypoint':True,'note':'old'}];db={1:{'id':1,'n':'Quest'}};npc={'enemies':[{'id':9,'name':'Example','questEnds':[1],'friendlyToFaction':'A','spawns':[{'zoneMapId':1,'x':25,'y':25,'coordUnit':'percent'}]}]};out,edits=resolve_draft_endpoints(steps,db,npc,'Alliance');self.assertEqual(len(edits),1);self.assertFalse(out[0].get('gameWaypoint'));self.assertTrue(steps[0]['gameWaypoint']);self.assertFalse(resolve_draft_endpoints(steps,db,npc,'Horde')[1]);npc['enemies'].append({**npc['enemies'][0],'id':10});self.assertFalse(resolve_draft_endpoints(steps,db,npc,'Alliance')[1])
    def test_flight_known_faction(self):
        d={'flightNodes':[{'id':1,'factionMask':1},{'id':2,'factionMask':1}], 'flightPaths':[{'from':1,'to':2,'lengthYards':100,'copper':5,'factionMask':1,'accessReview':False}]};self.assertIsNone(flights(d,1,2,'Alliance',[1]));self.assertIsNone(flights(d,1,2,'Horde',[1,2]));self.assertEqual(flights(d,1,2,'Alliance',[1,2])['referenceYards'],100);self.assertIsNone(flights(d,2,1,'Alliance',[1,2]))
    def test_measured_export(self):
        def s(t,kind,note='',x=.2):return {'t':t,'kind':kind,'note':note,'map':1,'x':x,'y':.2,'level':1,'xp':0,'xpMax':XP[1]}
        data={'schema':1,'sessions':[{'build':'123','complete':True,'samples':[s(0,'start'),s(5,'mark','travel-start walk'),s(65,'mark','travel-end walk',.4),s(70,'stop')]}]};rows,report=export(data);self.assertEqual(rows[0]['seconds'],60);self.assertEqual(rows[0]['to'],[1,40.,20.]);self.assertEqual(report['measurements'],1)
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'x.json';p.write_text(json.dumps(rows),encoding='utf-8');self.assertEqual(len(observations(p,'123')),1);self.assertEqual(len(observations(p,'other')),0);self.assertRaises(ValueError,observations,p)
    def test_optimization_order_and_dependency(self):
        class T:
            def distance(self,a,b):return abs(a[1]-b[1]),'terrain_reference'
        def s(q,act,x):return {'questId':q,'action':act,'zoneMapId':1,'x':x,'y':10}
        steps=[s(q,act,x) for q in (1,2) for act,x in [('ACCEPT',10),('COMPLETE',90),('TURNIN',10)]];db={1:{'req':1},2:{'req':1}}
        out,edits=optimize(steps,T(),db,{1:1,2:1},(1,10,10));self.assertTrue(edits);self.assertEqual([x['questId'] for x in out if x['action']=='TURNIN'],[1,2]);self.assertEqual(len(out),6);db[2]['pre']=[1];self.assertFalse(optimize(steps,T(),db,{1:1,2:1},(1,10,10))[1])
if __name__=='__main__':unittest.main()
