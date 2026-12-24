import csv, io, json, pathlib, shutil, subprocess, sys, tempfile, unittest, importlib.util
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('export_test', ROOT/'Export-DraftingSelection.py'); m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
HEADER='Repère;Valeur;Tolérance;Commentaire;Page;Zone\n'
BODY='1;17,4 ;[0, 0,05];;1;F4\n2;Ø 33,1 ;[0,06, 0,1];;1;G4\n3;Ø 23 ;±0,1;;1;F2\n4;Ø 28,3 ;[−0,1, 0];;1;E1\n5;30° ;;;1;F3\n6;;;;1;G1\n7;R 0,5 ;;;1;G1\n'
class CsvImport(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name);shutil.copytree(ROOT.parent/'DrawingCore',self.p/'DrawingCore');self.src=self.p/'Tableau.csv';self.src.write_text(HEADER+BODY,encoding='utf-8-sig')
    def test_import(self):
        r=m._control.read_source(self.src);self.assertEqual(len(r),7);self.assertEqual([x['marker'] for x in r if x['minimum'] is not None],[1,2,3,4]);self.assertEqual(r[1]['minimum'],'33.16');self.assertEqual(r[1]['maximum'],'33.2');self.assertEqual(r[3]['minimum'],'28.2');self.assertIsNone(r[5]['nominal']);self.assertEqual(r[4]['type'],'angle');self.assertEqual(r[6]['type'],'radius')
    def test_four_column_native_csv_and_limits(self):
        self.src.write_text('Repère;Valeur;Tolérance;Commentaire\n1;3;[0, 0,1];\n2;9,8;[0,28, 0,316];\n3;;;;\n'.replace('3;;;;','3;;;')+'4;Texte par défaut;;\n',encoding='utf-8-sig')
        rows=m._control.prepared_rows(m._control.read_source(self.src),'m')
        self.assertEqual(len(rows),4)
        self.assertEqual((rows[0]['minimum'],rows[0]['maximum']),('3','3.1'))
        self.assertEqual((rows[1]['minimum'],rows[1]['maximum']),('10.08','10.116'))
        self.assertFalse(m.attribute_eligible(rows[3]));self.assertIsNone(rows[2]['nominal'])
        self.assertEqual(rows[1]['source_column_6'],'')
        cap=m.spc.parse_cap_text(m.cap_payload(rows[:2],'PTEST').decode('utf-16'))
        self.assertEqual(cap.records[1].fields[20:23],['10.0800','10.1160','10.0980'])
    def test_four_column_native_table(self):
        a={'schema':'tsm-drafting-dimensions-audit/1','status':'read-completed-review-required','read_only':True,'documents':[{'name':'TEST','revision':'r','dirty_before':False,'dirty_after':False,'dirty_unchanged':True,'page_count':1,'tables':[{'native_type':'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity','id':'1','columns':4,'rows':1,'cells':[dict(row=0,column=i,text=t,status='read') for i,t in enumerate(['1','9,8','[0,28, 0,316]',''])]}]}]}
        r=m._control.rows_from(a)[0];self.assertEqual(r['maximum'],'10.116');self.assertEqual(r['source_column_5'],'1')
    def test_invalid_csv(self):
        for body in ('wrong\n',HEADER+BODY+BODY,HEADER+'1;17;[0, 0,1];;1\n'):
            self.src.write_text(body,encoding='utf-8-sig');self.assertRaises(ValueError,m._control.read_source,self.src)
    def test_isolated_csv_without_spc(self):
        for n in ('Export-DraftingSelection.py','Build-DraftingControl.py'):shutil.copy(ROOT/n,self.p/n)
        q=self.p/'request.json';dest=self.p/'out.csv';q.write_text(json.dumps(dict(mode='csv',indices=[0,5],output=str(dest))))
        proc=subprocess.run([sys.executable,'-I',str(self.p/'Export-DraftingSelection.py'),str(self.src),str(q)],capture_output=True);self.assertEqual(proc.returncode,0,proc.stderr);self.assertEqual(len(list(csv.DictReader(io.StringIO(dest.read_text(encoding='utf-8-sig')),delimiter=';'))),2)
    def test_isolated_cap(self):
        for n in ('Export-DraftingSelection.py','Build-DraftingControl.py','SPC_Cap_Engine.py'):shutil.copy(ROOT/n,self.p/n)
        q=self.p/'request.json';dest=self.p/'out.cap';q.write_text(json.dumps(dict(mode='cap',indices=[0,1,2,3],output=str(dest),pn='PTEST_FICTIF',review_confirmed=True)))
        proc=subprocess.run([sys.executable,'-I',str(self.p/'Export-DraftingSelection.py'),str(self.src),str(q)],capture_output=True);self.assertEqual(proc.returncode,0,proc.stderr);doc=m.spc.parse_cap_file(str(dest));self.assertEqual(m.spc.verify_cap_document(doc)[1:],(0,0));self.assertEqual(len(doc.records),4);self.assertEqual(doc.records[1].fields[20:23],['33.1600','33.2000','33.1800'])
    def test_ambiguous_tol(self):
        for t in ('[0,0,05]','[0;0]','H7','±-0,1'):
            self.assertEqual(m._control.explicit_bounds(t),(None,None))
if __name__=='__main__':unittest.main(verbosity=2)
