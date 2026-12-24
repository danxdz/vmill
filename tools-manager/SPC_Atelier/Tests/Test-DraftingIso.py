import json, tempfile, subprocess, sys, unittest, importlib.util, pathlib
from decimal import Decimal
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('iso_export',ROOT/'Export-DraftingSelection.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
c=m._control
HEADER='Repère;Valeur;Tolérance;Commentaire;Page;Zone\n'
BODY='1;17,4;[0, 0,05];;1;A\n2;15,8;;;1;A\n3;4,6;;;1;B\n4;Ø 33,1;;;1;C\n5;30°;;;1;D\n6;R 0,5;;;1;D\n7;10;H7;;1;E\n8;12;;REF;1;E\n9;;;;1;F\n10;0,2;;;1;F\n'
class Iso(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
        self.src=self.p/'Tableau.csv';self.src.write_text(HEADER+BODY,encoding='utf-8-sig');self.rows=c.read_source(self.src)
    def test_exact_boundaries(self):
        for n,f,g in [('0.5','.05','.1'),('3','.05','.1'),('3.001','.05','.1'),('6','.05','.1'),('6.001','.1','.2'),('30','.1','.2'),('30.001','.15','.3'),('120','.15','.3'),('120.001','.2','.5'),('400','.2','.5'),('400.001','.3','.8'),('1000','.3','.8'),('1000.001','.5','1.2'),('2000','.5','1.2'),('2000.001',None,'2'),('4000',None,'2'),('4000.001',None,None),('0.499',None,None)]:
            for k,v in [('f',f),('m',g)]: self.assertEqual(c.iso_linear_tolerance(n,k),Decimal(v) if v is not None else None,(n,k))
    def test_provenance_and_preservation(self):
        r=c.apply_general_tolerances(self.rows,'m'); self.assertEqual(r[0]['lower'],'0');self.assertEqual(r[0]['upper'],'0.05');self.assertEqual(r[0]['tolerance_origin'],'Plan (explicite)')
        self.assertEqual([x['marker'] for x in r if x['status']=='limits-from-iso-proposal'],[2,3,4]);self.assertEqual((r[1]['minimum'],r[1]['maximum']),('15.6','16.0'));self.assertEqual(r[3]['upper'],'0.3');self.assertIsNone(self.rows[1]['upper'])
        self.assertEqual(c.apply_general_tolerances(self.rows,'f')[1]['upper'],'0.1');self.assertIsNone(c.apply_general_tolerances(self.rows,'off')[1]['upper'])
    def test_no_guess_native_or_nonblank(self):
        r=dict(self.rows[1],source='native-dimension',element_key='rev|1');self.assertIsNone(c.apply_general_tolerances([r],'m')[0]['upper'])
        for x in c.apply_general_tolerances(self.rows,'m')[4:]:
            if x['marker']==7:self.assertEqual(x['upper'],'0.015');self.assertEqual(x['status'],'limits-from-fit-review')
            else:self.assertIsNone(x['upper'])
        unknown=c.table_row(['11','10','h7','','1','A'],'FICTIF','r',None,0,'topsolid-csv');self.assertIsNone(c.apply_general_tolerances([unknown],'m')[0]['upper'])
    def test_cap_approval(self):
        r=c.apply_general_tolerances(self.rows,'m')[:4]
        self.assertRaisesRegex(ValueError,'confirmation ISO',m.cap_payload,r,'PTEST')
        doc=m.spc.parse_cap_text(m.cap_payload(r,'PTEST',True).decode('utf-16'));self.assertEqual(m.spc.verify_cap_document(doc)[1:],(0,0));self.assertEqual(doc.records[1].fields[20:23],['15.6000','16.0000','15.8000']);self.assertIn('ISO 2768-1:1989 m',doc.records[1].fields[1]);self.assertNotIn('ISO',doc.records[0].fields[1])
    def test_isolated_export_and_block(self):
        q=self.p/'req.json';dest=self.p/'out.cap';dest.write_bytes(b'old')
        def run(indices,confirm):
            q.write_text(json.dumps(dict(mode='cap',indices=indices,output=str(dest),pn='PTEST',review_confirmed=True,iso_class='m',iso_confirmed=confirm)))
            return subprocess.run([sys.executable,'-I',str(ROOT/'Export-DraftingSelection.py'),str(self.src),str(q)],capture_output=True)
        self.assertNotEqual(run([0,1],False).returncode,0);self.assertEqual(dest.read_bytes(),b'old');self.assertNotEqual(run([0,1,4],True).returncode,0);self.assertEqual(dest.read_bytes(),b'old')
        p=run([0,1,2,3],True);self.assertEqual(p.returncode,0,p.stderr);self.assertTrue(dest.read_bytes().startswith(b'\xff\xfe'))
    def test_csv_and_html_provenance(self):
        r=c.apply_general_tolerances(self.rows,'m');self.assertIn('ISO 2768-1:1989 m',m.csv_payload(r).decode('utf-8-sig'));h=c.make_html(r);self.assertIn('ISO 2768-1:1989 m',h);self.assertIn('data-min="—" data-max="—"><td>2</td>',h)
if __name__=='__main__':unittest.main(verbosity=2)
