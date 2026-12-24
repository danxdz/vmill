import unittest, pathlib, math, sys
from step_provider import extract
ROOT=pathlib.Path(__file__).parent/'examples'
def near(a,b):return math.dist(a,b)<1e-6
def intersection(axis,plane):
    a,d=axis['origin'],axis['direction'];p,n=plane['origin'],plane['direction'];den=sum(x*y for x,y in zip(d,n));t=sum((x-y)*z for x,y,z in zip(p,a,n))/den;return [x+t*y for x,y in zip(a,d)]
class TestProvider(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.h=extract(ROOT/'holder.step');cls.t=extract(ROOT/'tool.step')
    def test_closed_solids(self):
        self.assertEqual(self.h['solid_count'],1);self.assertEqual(self.t['solid_count'],1)
    def test_geometry_ids_unique(self):
        for d in [self.h,self.t]:
            ids=[e['id'] for k in ['faces','edges','vertices'] for e in d[k]];self.assertEqual(len(ids),len(set(ids)))
    def test_triangles_valid(self):
        for d in [self.h,self.t]:
            for f in d['faces']:self.assertEqual(len(f['indices'])%3,0);self.assertTrue(all(0<=i<len(f['positions']) for i in f['indices']))
    def test_mount_axis_plane(self):
        h={f['id']:f for f in self.h['faces']};t={f['id']:f for f in self.t['faces']};self.assertEqual(h['F6']['kind'],'cylinder');self.assertEqual(t['F1']['kind'],'cylinder');self.assertTrue(near(intersection(h['F6'],h['F7']),[0,0,12]));self.assertTrue(near(intersection(t['F1'],t['F2']),[0,0,0]));self.assertTrue(near(t['F4']['center'],[0,0,60]));self.assertAlmostEqual(h['F6']['radius'],5)
    def test_deterministic_reference_order(self):
        a=extract(ROOT/'holder.step');self.assertEqual([(f['id'],f['kind'],f['origin']) for f in self.h['faces']],[(f['id'],f['kind'],f['origin']) for f in a['faces']])
if __name__=='__main__':unittest.main()
