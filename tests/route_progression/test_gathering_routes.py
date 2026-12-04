import sys,pathlib,unittest,math,itertools
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'tools'))
from gathering_routes import cycle,Terrain
class Gather(unittest.TestCase):
 def test_exact_cycle(self):
  pts=[(0,0),(1,1),(1,0),(0,1)];m=[[math.dist(a,b) for b in pts] for a in pts];a,b,o=cycle(m);self.assertGreater(a,b);self.assertAlmostEqual(b,4);self.assertEqual(o[0],1);self.assertEqual(sorted(o),[1,2,3,4])
 def test_ties_keep_order(self):
  a,b,o=cycle([[0,1,1],[1,0,1],[1,1,0]]);self.assertEqual(a,b);self.assertEqual(o,[1,2,3])
 def test_disconnected_and_wet(self):
  # One dry region in the first cell only; second cell is water-only.
  # mask=65535 (P//), conn=0 (AAA), wet flag, subcell centre code A.
  dry='P//AAA0A';wet='P//AAA1A';empty='AAAAAAAA';raw=dry+empty*2+wet+empty*2+empty*6;t=Terrain(2,[0,0,100,100],raw);self.assertIsNotNone(t.locate((.1,.1)));self.assertIsNone(t.locate((.6,.1)));self.assertIsNone(t.matrix([(.1,.1),(.6,.1)])[0])
if __name__=='__main__':unittest.main()
