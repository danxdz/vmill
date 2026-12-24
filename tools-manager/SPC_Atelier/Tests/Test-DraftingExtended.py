import importlib.util,sys,pathlib,tempfile,unittest,csv,io
from decimal import Decimal as D
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('ext_export',ROOT/'Export-DraftingSelection.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);c=m._control
class Extended(unittest.TestCase):
    def row(self,label,tol='',extra='',marker='1',zone='F4'):
        return c.table_row([marker,label,tol,extra,'1',zone],'FICTIF','r',None,0,'topsolid-csv')
    def test_u8_and_U8_subranges(self):
        for n,l,h in [('3','0.018','0.032'),('24','0.041','0.074'),('24.001','0.048','0.081'),('40','0.060','0.099'),('40.001','0.070','0.109'),('500','0.540','0.637')]:
            self.assertEqual(c.fit_bounds(n,'u8'),(D(l),D(h)));self.assertEqual(c.fit_bounds(n,'U8'),(-D(h),-D(l)))
        self.assertEqual(c.fit_bounds(501,'u8'),(None,None))
    def test_fit_and_zone_cap(self):
        r=self.row('Ø25','u8');self.assertEqual((r['minimum'],r['maximum']),('25.048','25.081'))
        doc=m.spc.parse_cap_text(m.cap_payload([r],'PTEST').decode('utf-16'));self.assertEqual(doc.records[0].fields[20:23],['25.0480','25.0810','25.0645']);self.assertIn('Zone F4',doc.records[0].fields[1])
    def test_angles(self):
        r=self.row('30°','±30′');self.assertEqual((r['minimum'],r['maximum']),('29.5','30.5'))
        r=self.row('30°');self.assertIsNone(c.prepared_rows([r],'m')[0]['upper']);a=c.edited_row(r,dict(mode='angle-iso',confirmed=True,nominal='30',type='angle',unit='°',iso_class='m',shorter_side='20'));self.assertEqual(a['upper'],'0.5');doc=m.spc.parse_cap_text(m.cap_payload([a],'PTEST',True,True).decode('utf-16'));f=doc.records[0].fields;self.assertEqual((f[14],f[20],f[21]),('°','29.5000','30.5000'))
        self.assertEqual(c.iso_angle_tolerance(10,'m'),D(1));self.assertEqual(c.iso_angle_tolerance('10.001','f'),D('.5'))
    def test_chamfer(self):
        r=self.row('1 × 45°');h,a=c.expand_compound_rows([r]);self.assertEqual((h['type'],a['type'],a['marker']),('chamfer','angle','1.A'));self.assertEqual(a['source_column_6'],'F4');out=c.prepared_rows([h,a],'m');self.assertEqual(out[0]['upper'],'0.2');self.assertIsNone(out[1]['upper']);self.assertRaises(ValueError,m.cap_payload,out,'PTEST',True)
        doc=m.spc.parse_cap_text(m.cap_payload(out[:1],'PTEST',True).decode('utf-16'));self.assertIn('angle séparé',doc.records[0].fields[1])
        r=self.row('1 × 45°','±0,1');self.assertEqual(len(c.expand_compound_rows([r])),1);self.assertIsNone(c.prepared_rows([r],'m')[0]['upper'])
    def test_radius_requires_classification(self):
        r=self.row('R1');self.assertIsNone(c.prepared_rows([r],'m')[0]['upper']);r=c.edited_row(r,dict(mode='edge-iso',confirmed=True,nominal='1',type='radius',unit='mm',iso_class='m'));self.assertEqual(r['upper'],'0.2')
    def test_zones_csv(self):
        text=m.csv_payload([self.row('25')]).decode('utf-8-sig');d=next(csv.DictReader(io.StringIO(text),delimiter=';'));self.assertEqual((d['Page'],d['Zone']),('1','F4'))
    def test_unknown_fit_not_defaulted(self):
        r=self.row('Ø25','u9');self.assertIsNone(c.prepared_rows([r],'m')[0]['upper'])
if __name__=='__main__':unittest.main(verbosity=2)
