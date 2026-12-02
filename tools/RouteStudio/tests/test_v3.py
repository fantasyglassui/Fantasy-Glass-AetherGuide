import unittest, tempfile, copy, json
from pathlib import Path
from studio.engine import Studio,World,coords,XP,Player
from studio.intake import npcs,feasibility,LiteralReader
from studio.world_import import merge_world,area_map,terrain_inventory
from studio.calibration import analyze
from studio.fullbuild import authored
from generate import validate,database
from routeio import read_json
E=Path(__file__).resolve().parents[1]/'examples'
class V3(unittest.TestCase):
    def test_batch_saves_travel_and_log(self):
        db={};p={'id':'batch','title':'Synthetic batch','family':'campaign','faction':'Alliance','startLevel':12,'targetLevel':60,'start':{'zoneMapId':123456,'x':10,'y':10},'questLogCap':2,'vendorEverySeconds':0,'trainingEveryLevels':0,'overrides':{}}
        world=World({'nodes':[{'id':'a','zoneMapId':123456,'x':10,'y':10},{'id':'b','zoneMapId':123456,'x':90,'y':90}],'edges':[{'from':'a','to':'b','seconds':100,'reviewed':True,'both':True}]})
        for qid in (1,2):
            db[qid]={'id':qid,'n':str(qid),'z':'Test','lv':12,'req':1,'xp':1000,'side':'A'}
            p['overrides'][str(qid)]={'steps':[{'action':'ACCEPT',**coords(world.nodes['a'])},{'action':'COMPLETE',**coords(world.nodes['b'])},{'action':'TURNIN',**coords(world.nodes['a'])}],'restrictionsReviewed':True,'seconds':60}
        s=Studio(db,p,{'Test':123456},world);a,b=s.run('xp'),s.run('beam');validate(b['guide']);self.assertEqual(a['completedQuestIds'],b['completedQuestIds']);self.assertEqual(a['travelSeconds'],400);self.assertEqual(b['travelSeconds'],200);self.assertEqual(max(e['peakQuestLog'] for e in b['events'] if e['kind']=='batch'),2)
        p['questLogCap']=1;c=Studio(db,p,{'Test':123456},world).run('beam');self.assertEqual(c['travelSeconds'],400);self.assertEqual(max(e['peakQuestLog'] for e in c['events'] if e['kind']=='batch'),1)
        p['questLogCap']=2;p['overrides']['1']['excl']=[2];d=Studio(db,p,{'Test':123456},world).run('beam');self.assertEqual(len(d['completedQuestIds']),1)
    def test_full_chain_beam(self):
        db,_=database(E/'studio-full-curve-db.json');p=read_json(E/'studio-full-curve-plan.json');r=Studio(db,p,read_json(E/'synthetic-maps.json'),World(read_json(E/'studio-world.json'))).run('beam');self.assertEqual(r['level'],60);self.assertEqual(r['xpEarned'],4084700);self.assertEqual(len(r['completedQuestIds']),59)
    def test_npcs_and_review(self):
        data='''QuestieDB.npcData = [[return {
[1] = {'Example',42,42,10,12,2,{[12]={{43.25,66.19}}},nil,12,nil,nil,12,"A","Trainer",16},
[2] = {'Rare',42,42,10,12,4,{[13]={{1,2}}},nil,13,nil,nil,14,nil,nil,0},
}]]'''
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'npc.lua';f.write_text(data);r=npcs(f,{'12':1429});self.assertEqual(r['parsedRows'],2);self.assertTrue(r['enemies'][0]['elite']);self.assertTrue(r['enemies'][1]['rare']);self.assertFalse(r['enemies'][1]['elite']);self.assertEqual(r['unmappedAreaIds'],[13]);self.assertFalse(r['services'][0]['reviewed'])
        w=merge_world({},r,[],{'provenance':'synthetic'});self.assertEqual(len(w['enemies']),2);self.assertEqual(w['nodes'],[])
        review={'provenance':'synthetic','services':[{**r['services'][0],'reviewed':True,'evidence':'test evidence','class':'MAGE'}]};w=merge_world({},r,[],review);self.assertEqual(len(w['nodes']),1);self.assertTrue(w['nodes'][0]['services'][0]['reviewed'])
        review['services'][0]['evidence']='';self.assertRaises(ValueError,merge_world,{},r,[],review)
    def test_area_crosswalk(self):self.assertEqual(area_map([{'areaId':40,'uiMapId':1436},{'areaId':3,'uiMapId':None}]),{'40':1436})
    def test_terrain_inventory(self):
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'terrain.lua';f.write_text('SL.TerrainHiGrid = 96\nSL.TerrainHi[1411] = "P9216"\n');r=terrain_inventory(f);self.assertEqual(r['maps'],[{'zoneMapId':1411,'encodedLength':5}])
    def test_literal_rejects_code(self):self.assertRaises(ValueError,lambda:LiteralReader('{ os.execute("x") }',0).value())
    def test_calibration(self):
        a={'t':0,'kind':'start','level':1,'xp':300,'xpMax':400};b={'t':120,'kind':'stop','level':2,'xp':100,'xpMax':900};d={'schema':1,'sessions':[{'complete':True,'samples':[a,b],'build':'synthetic'}]};r=analyze(d);self.assertEqual(r['weightedXPPerHour'],6000);self.assertEqual(r['sessions'][0]['xp'],200);d['sessions'][0]['samples'][1]['xpMax']=1000;self.assertEqual(len(analyze(d)['rejected']),1)
    def test_feasibility_hash(self):
        db={1:{'id':1,'side':'A','xp':400,'req':1,'lv':1,'start':{'x':0,'y':0}}};r=feasibility(db)['results']['A'];self.assertEqual(r['level'],2);self.assertEqual(r['quests'],1);self.assertEqual(r['questSequenceFNV32'],((2166136261^1)*16777619)&0xffffffff)
    def test_authored_variants(self):
        s=[{'action':'ACCEPT','questId':1,'zoneMapId':1429,'x':10,'y':10},{'action':'TURNIN','questId':1,'zoneMapId':1429,'x':20,'y':20}];g={'id':'g','category':'Complete Campaign (12-60)','faction':'Alliance','steps':s};r={'files':{'x.lua':[g]}};self.assertEqual(authored(r,'Alliance','Human','WARRIOR')['1']['steps'],s);g2=copy.deepcopy(g);g2['steps'][1]['x']=30;r['files']['x.lua'].append(g2);self.assertNotIn('1',authored(r,'Alliance','Human','WARRIOR'))
if __name__=='__main__':unittest.main()
