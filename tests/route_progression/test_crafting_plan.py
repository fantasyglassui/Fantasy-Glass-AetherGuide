import sys,pathlib,unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'tools'))
from crafting_plan import plan
class TestPlan(unittest.TestCase):
 def setUp(self):self.d={'source':'synthetic test only','build':'fixture','license':'fixture','reviewed_skill_caps':{'Alchemy':[4]},'recipes':[{'id':1,'profession':'Alchemy','reviewed':True,'acquisition_confirmed':True,'unlock_skill':1,'orange_until':3,'reagents':[{'id':1,'count':2}]},{'id':2,'profession':'Alchemy','reviewed':True,'acquisition_confirmed':True,'unlock_skill':3,'orange_until':4,'reagents':[{'id':2,'count':3}]}]}
 def test_model(self):
  p=plan(self.d,'Alchemy',1,4);self.assertTrue(p['complete']);self.assertEqual(p['reagents'],{1:4,2:3});self.assertEqual(len(p['stages']),2)
 def test_gap(self):
  self.d['recipes'][1]['acquisition_confirmed']=False;p=plan(self.d,'Alchemy',1,4);self.assertFalse(p['complete']);self.assertEqual(p['modeled_reached'],3)
 def test_cap(self):self.assertEqual(plan(self.d,'Alchemy',1,5)['blocker'],'reviewed trainer cap unavailable')
 def test_provenance(self):
  self.d.pop('license');self.assertRaises(ValueError,plan,self.d,'Alchemy',1,4)
 def test_cost(self):
  self.d['prices_copper']={'1':4,'2':2};self.assertIn('lowest',plan(self.d,'Alchemy',1,4)['objective'])
if __name__=='__main__':unittest.main()
