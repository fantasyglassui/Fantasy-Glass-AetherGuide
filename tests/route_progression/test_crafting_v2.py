import sys,pathlib,unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'tools'))
from crafting_plan_v2 import plan
class Craft(unittest.TestCase):
 def setUp(self):
  self.d={'source':'synthetic only','build':'fixture','license':'fixture','inventory':{'1':1},'prices_copper':{'1':10,'2':25},'recipes':[{'id':1,'profession':'Alchemy','reviewed':True,'acquisition_confirmed':True,'unlock_skill':1,'orange_until':3,'reagents':[{'id':1,'count':2}],'output':{'id':2,'count':1}},{'id':2,'profession':'Alchemy','reviewed':True,'acquisition_confirmed':True,'unlock_skill':3,'orange_until':5,'reagents':[{'id':2,'count':1}]}],'reviewed_training':[{'profession':'Alchemy','reviewed':True,'acquisition_confirmed':True,'cap':4,'requires_cap':3,'min_skill':2,'fee_copper':7}]}
 def test_reuse_and_training(self):
  r=plan(self.d,'Alchemy',1,4,3);self.assertTrue(r['complete']);self.assertEqual(r['purchases'],{1:3});self.assertEqual(r['modeled_total_copper'],37);self.assertEqual(r['trainer_fees_copper'],7);self.assertEqual(sum(e.get('crafts',0) for e in r['events']),3);training=[e for e in r['events'] if e['action']=='train_rank'];self.assertEqual(len(training),1);self.assertIn(training[0]['skill'],(2,3))
 def test_no_training(self):
  self.d['reviewed_training']=[];r=plan(self.d,'Alchemy',1,4,3);self.assertEqual(r['modeled_reached'],3);self.assertIn('training',r['blocker'])
 def test_unknown_unlock(self):
  self.d['recipes'][1]['acquisition_confirmed']=False;r=plan(self.d,'Alchemy',1,4,3);self.assertFalse(r['complete']);self.assertIn('orange recipe',r['blocker'])
 def test_missing_price(self):
  self.d['prices_copper'].pop('2');r=plan(self.d,'Alchemy',1,4,3);self.assertIsNone(r['modeled_total_copper']);self.assertIn('prices incomplete',r['objective'])
 def test_training_threshold(self):
  self.d['reviewed_training'][0]['min_skill']=3;self.d['reviewed_training'][0]['acquisition_confirmed']=False;r=plan(self.d,'Alchemy',1,4,3);self.assertEqual(r['modeled_reached'],3)
 def test_reject_bad_data(self):
  self.d['reviewed_training'][0]['fee_copper']=-1;self.assertRaises(ValueError,plan,self.d,'Alchemy',1,4,3)
if __name__=='__main__':unittest.main()
