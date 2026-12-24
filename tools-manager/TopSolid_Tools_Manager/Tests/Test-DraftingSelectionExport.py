import csv, importlib.util, io, json, pathlib, subprocess, sys, tempfile, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
spec=importlib.util.spec_from_file_location('selection_export',ROOT/'Export-DraftingSelection.py')
mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
spc=mod.spc

def audit():
    values=[['1','17,425','[0;+0,05]','','1','A'],['2','15,8','','','1','B'],['3','Ø33,18','[+0,06;+0,10]','','1','C'],['4','45°','[-0,1;+0,1]','','1','D'],['5','7,525','[0;0]','','1','E']]
    return {'schema':'tsm-drafting-dimensions-audit/1','read_only':True,'status':'read-completed-review-required','documents':[{'name':'TEST-FICTIF','revision':'B','dirty_unchanged':True,'dirty_before':False,'dirty_after':False,'tables':[{'native_type':'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity','id':'12','rows':len(values),'columns':6,'cells':[{'row':i,'column':j,'status':'read','text':v} for i,r in enumerate(values) for j,v in enumerate(r)]}]}]}
class Exports(unittest.TestCase):
    def setUp(self): self.rows=mod._control.rows_from(audit())
    def test_selected_csv_excel(self):
        data=mod.csv_payload(mod.selected_rows(self.rows,[0,2]));self.assertTrue(data.startswith(b'\xef\xbb\xbf'))
        rows=list(csv.DictReader(io.StringIO(data.decode('utf-8-sig')),delimiter=';'));self.assertEqual([x['Repère'] for x in rows],['1','3']);self.assertEqual(rows[1]['Min'],'33,24');self.assertEqual(rows[0]['Nominal'],'17,425')
    def test_all_csv_preserves_unknown(self):
        rows=list(csv.DictReader(io.StringIO(mod.csv_payload(self.rows).decode('utf-8-sig')),delimiter=';'));self.assertEqual(len(rows),5);self.assertEqual(rows[1]['Tol-'],'');self.assertEqual(rows[3]['Unité'],'°')
    def test_cap_uses_spc_engine(self):
        data=mod.cap_payload(mod.selected_rows(self.rows,[0,2]),'PTEST');self.assertTrue(data.startswith(b'\xff\xfe'));doc=spc.parse_cap_text(data.decode('utf-16'));self.assertEqual(spc.verify_cap_document(doc)[1:],(0,0));self.assertEqual(len(doc.records),2)
        f=doc.records[0].fields;self.assertEqual((f[20],f[21],f[22]),('17.4250','17.4750','17.4500'));self.assertEqual(doc.records[1].fields[20:23],['33.2400','33.2800','33.2600']);self.assertTrue(all(len(r.fields)==77 for r in doc.records))
    def test_reject_invalid_selection(self):
        for indices in ([],[0,0],[-1],[True],[99]):
            with self.assertRaises(ValueError):mod.selected_rows(self.rows,indices)
    def test_cap_blocks_any_unresolved_angle_zero(self):
        for i in (1,4):
            with self.assertRaisesRegex(ValueError,'CAP bloqué'):mod.cap_payload(mod.selected_rows(self.rows,[0,i]),'PTEST')
        # 45° [-0,1;+0,1]: exported in decimal degrees with unit '°' since 11.3.
        doc=spc.parse_cap_text(mod.cap_payload(mod.selected_rows(self.rows,[0,3]),'PTEST',experimental_confirmed=True).decode('utf-16'))
        self.assertEqual([r.fields[14] for r in doc.records],['mm','°']);self.assertEqual(doc.records[1].fields[20:22],['44.9000','45.1000'])
    def test_cap_rejects_mismatched_bounds(self):
        with self.assertRaisesRegex(ValueError,'incohérentes'):mod.cap_payload([{**self.rows[0],'maximum':'17.999'}],'PTEST')
    def test_cli_no_partial_or_overwrite_on_error(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d);a=p/'audit.json';a.write_text(json.dumps(audit()));q=p/'request.json';dest=p/'test.cap';dest.write_bytes(b'old')
            def run(indices,confirm):
                q.write_text(json.dumps({'mode':'cap','indices':indices,'output':str(dest),'pn':'PTEST','review_confirmed':confirm}));return subprocess.run([sys.executable,str(ROOT/'Export-DraftingSelection.py'),str(a),str(q)],capture_output=True)
            self.assertNotEqual(run([0,1],True).returncode,0);self.assertEqual(dest.read_bytes(),b'old');self.assertNotEqual(run([0],False).returncode,0);self.assertEqual(dest.read_bytes(),b'old');self.assertEqual(run([0],True).returncode,0);self.assertTrue(dest.read_bytes().startswith(b'\xff\xfe'))
    def test_actual_blocked_audit_refused(self):
        a=audit();a['status']='blocked-or-partial'
        with self.assertRaises(ValueError):mod._control.rows_from(a)
if __name__=='__main__':unittest.main(verbosity=2)
