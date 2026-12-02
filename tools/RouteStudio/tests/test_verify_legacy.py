import unittest
from verify_quests import assess
class Audit(unittest.TestCase):
    def setUp(self): self.r={'guide_id':'a','step':'1','quest_id':'12','action':'ACCEPT','faction':'Alliance','min_level':'9','pre':'','x':'56.3','y':'47.5','unit':'percent','map_id':'1436','game_waypoint':'','objective':''};self.q={'id':12,'req':9,'side':'A','start':{'z':'Westfall','n':'NPC','x':56.3,'y':47.5},'pre':[1]}
    def status(self,q=None,maps=None,obs=None):return [s for s,_ in assess(self.r,self.q if q is None else q, maps or {},obs or {},2)]
    def test_match(self):self.assertIn('REFERENCE_COORDINATE_NEAR',self.status(maps={'1436':'Westfall'}));self.assertIn('PREREQUISITE_REFERENCE_REVIEW',self.status(maps={'1436':'Westfall'}))
    def test_unmapped(self):self.assertIn('MAP_CROSSWALK_REQUIRED',self.status())
    def test_coordinate_far(self):self.r['x']='12';self.assertIn('REFERENCE_COORDINATE_REVIEW',self.status(maps={'1436':'Westfall'}))
    def test_dynamic(self):self.r['game_waypoint']='yes';self.assertIn('SERVER_WAYPOINT_PENDING',self.status());self.assertIn('SERVER_WAYPOINT_OBSERVED',self.status(obs={('a','1'):{'questId':'12','mapId':'1436','x':'56','y':'47','build':'test'}}))
    def test_level(self):self.r['min_level']='8';self.assertIn('LEVEL_BELOW_REFERENCE',self.status())
    def test_inferred_end(self):self.r['action']='TURNIN';self.assertIn('REFERENCE_END_INFERRED_NEAR',self.status(maps={'1436':'Westfall'}))
if __name__=='__main__':unittest.main()
