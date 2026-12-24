import base64, importlib.util, json, pathlib, tempfile, unittest, subprocess, sys
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('dossier_inspection',ROOT/'Build-DossierInspection.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Dossier(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
  self.audit=self.p/'plan.csv';self.audit.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;3;;;1;A\n2;Ø25 H7;;;1;B\n3;R2;;;1;C\n',encoding='utf-8-sig')
  self.rows=m.export._control.prepared_rows(m.export._control.read_source(self.audit),'m');self.req=dict(cam_document_id='cam',pn='FICTIF',iso_class='m',review_confirmed=True,iso_confirmed=True,indices=[0,1,2],evidence_keys=[r['evidence_key'] for r in self.rows],effective_keys=[r['effective_key'] for r in self.rows],cap_keys=[r['effective_key'] for r in self.rows[:2]])
 def test_frozen_bytes(self):
  p=m.snapshot(self.audit,self.req);self.assertEqual(len(p['rows']),3);self.assertEqual(len(p['cap_keys']),2);self.assertEqual(base64.b64decode(p['cap_b64']),m.export.cap_payload(self.rows[:2],'FICTIF',True));self.assertEqual(base64.b64decode(p['csv_b64']),m.export.csv_payload(self.rows));self.assertEqual(p['measurements'],{})
 def test_fail_closed(self):
  for change in [dict(review_confirmed=False),dict(iso_confirmed=False),dict(cam_document_id=''),dict(cap_keys=[]),dict(effective_keys=['wrong']),dict(evidence_keys=['wrong'])]:
   with self.subTest(change=change),self.assertRaises(ValueError):m.snapshot(self.audit,{**self.req,**change})
 def test_only_selected(self):
  r=self.rows[2];p=m.snapshot(self.audit,{**self.req,'indices':[2],'evidence_keys':[r['evidence_key']],'effective_keys':[r['effective_key']],'cap_keys':[]});self.assertEqual(len(p['rows']),1);self.assertIsNone(p['cap_b64'])
 def test_isolated_cli(self):
  req=self.p/'request.json';req.write_text(json.dumps(self.req));out=self.p/'snapshot.json';subprocess.run([sys.executable,'-I',str(ROOT/'Build-DossierInspection.py'),str(self.audit),str(req),str(out)],check=True);self.assertEqual(json.loads(out.read_text())['cap_keys'],self.req['cap_keys'])
if __name__=='__main__':unittest.main(verbosity=2)
