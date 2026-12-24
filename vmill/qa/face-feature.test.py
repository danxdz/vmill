import sys,unittest,copy
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'apps/desktop/cad'))
from face_feature import run
class Features(unittest.TestCase):
 def request(self):
  return {'body':{'kind':'box','size':[10,10,10],'center':[0,0,0],'rotation_deg':[0,0,0]},'feature':{'origin':[0,0,5],'u':[1,0,0],'v':[0,1,0],'profile':[[-2,-2],[2,-2],[2,2],[-2,2]],'depth':2,'operation':'cut'}}
 def test_cut_and_step_roundtrip(self):
  q=self.request();a=run(q);self.assertAlmostEqual(a['before'],1000,places=5);self.assertAlmostEqual(a['after'],968,places=5)
  q.pop('body');q['step']=a['step'];q['feature']['depth']=3;b=run(q);self.assertAlmostEqual(b['before'],968,places=5);self.assertAlmostEqual(b['after'],952,places=5)
 def test_extrude(self):
  q=self.request();q['feature']['operation']='add';a=run(q);self.assertAlmostEqual(a['after'],1032,places=5)
 def test_rotated_face(self):
  q=self.request();q['feature'].update(origin=[5,0,0],u=[0,1,0],v=[0,0,1]);self.assertAlmostEqual(run(q)['after'],968,places=5)
 def test_no_contact_rejected(self):
  q=self.request();q['feature']['origin']=[30,0,5]
  with self.assertRaises(ValueError):run(q)
 def test_detached_extrusion_rejected(self):
  q=self.request();q['feature'].update(origin=[30,0,5],operation='add')
  with self.assertRaises(ValueError):run(q)
 def test_empty_solid_rejected(self):
  q=self.request();q['feature'].update(profile=[[-6,-6],[6,-6],[6,6],[-6,6]],depth=20)
  with self.assertRaises(ValueError):run(q)
if __name__=='__main__':unittest.main()
