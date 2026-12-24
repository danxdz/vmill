import json, tempfile, subprocess, sys, unittest, importlib.util, pathlib
from decimal import Decimal as D
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('editor_export',ROOT/'Export-DraftingSelection.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);c=m._control
HEADER='Repère;Valeur;Tolérance;Commentaire;Page;Zone\n'
def native(i,display,value,suffix='',kind='Linear',unit='mm'):
    return {'id':str(i),'key':'rev|'+str(i),'status':'raw-read','native_type':'TopSolid.Cad.Drafting.DB.Dimensions.'+kind+'DimensionEntity','data':{'outDisplayedText':display,'outValue':value,'outUnitType':'Length','outUnitSymbol':unit,'outPrefix':'','outSuffix':suffix}}
def audit(*items):
    return {'schema':'tsm-drafting-dimensions-audit/1','read_only':True,'status':'read-completed-review-required','documents':[{'name':'FICTIF','revision':'rev','dirty_before':False,'dirty_after':False,'dirty_unchanged':True,'dimensions':list(items)}]}
def general(row,grade='m'):
    return {'mode':'general-verified','individual_tolerance_checked':True,'confirmed':True,'nominal':row['nominal'],'type':row['type'],'unit':'mm','iso_class':grade}
class Inspection(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
        self.src=self.p/'audit.json';self.src.write_text(json.dumps(audit(native(1,'3',.003),native(2,'1,8',.0018),native(3,'1,8',.0018),native(4,'17,4',.017425))))
        self.rows=c.read_source(self.src)
    def test_native_general_confirmation(self):
        self.assertIsNone(c.prepared_rows(self.rows,'m')[0]['upper'])
        self.assertIsNone(c.prepared_rows(self.rows,'off')[0]['upper'])
        self.assertIsNone(c.prepared_rows(self.rows,'f')[0]['upper'])
        edits={c.row_key(r):general(r) for r in self.rows[:3]}
        r=c.prepared_rows(self.rows,'m',edits);self.assertEqual(r[0]['maximum'],'3.1');self.assertEqual(r[1]['minimum'],'1.7');self.assertNotEqual(r[1]['evidence_key'],r[2]['evidence_key'])
        self.assertRaisesRegex(ValueError,'confirmation ISO',m.cap_payload,r[:3],'PTEST')
        doc=m.spc.parse_cap_text(m.cap_payload(r[:3],'PTEST',True).decode('utf-16'));self.assertEqual(m.spc.verify_cap_document(doc)[1:],(0,0));self.assertEqual(len(doc.records),3)
    def test_auto_native_safety(self):
        rows=c.rows_from(audit(native(1,'25',.025,'H7','Diameter'),native(2,'3',.003,'REF'),native(3,'3',.003,'','Radius'),native(4,'17,4',.017425),native(5,'3 ±0,02',.003),native(6,'3',None),native(7,'3',.003)))
        out=c.prepared_rows(rows,'m'); self.assertEqual([x['marker'] for x in out if x['status']=='limits-from-iso-proposal'],[])
        self.assertEqual(out[0]['upper'],'0.021'); self.assertEqual(out[4]['upper'],'0.02')
        self.assertRaises(ValueError,m.cap_payload,[out[6]],'PTEST')
    def test_conflict_requires_manual(self):
        r=self.rows[3];self.assertEqual(r['native_nominal_mm'],'17.425');self.assertEqual(r['status'],'nominal-conflict');self.assertIsNone(r['minimum']);self.assertRaises(ValueError,c.edited_row,r,general(r))
        fixed=c.edited_row(r,{'mode':'manual','confirmed':True,'nominal':'17,425','lower':'0','upper':'+0,05','type':'linear','unit':'mm','comment':'Contrôle vérifié'})
        self.assertEqual(fixed['maximum'],'17.475');self.assertEqual(fixed['label'],'17,4');self.assertEqual(fixed['native_display'],'17,4');self.assertEqual(m.spc.parse_cap_text(m.cap_payload([fixed],'PTEST').decode('utf-16')).records[0].fields[20:23],['17.4250','17.4750','17.4500'])
    def test_fit_table_boundaries(self):
        for n,code,l,h in [('3','H7','0','.010'),('3.001','H7','0','.012'),('10','h6','-.009','0'),('25','g6','-.020','-.007'),('500','g6','-.060','-.020')]:
            self.assertEqual(c.fit_bounds(n,code),(D(l),D(h)))
        for n,code in [('0','H7'),('500.01','H7'),('25','h7'),('25','G6'),('25','H7/g6')]:self.assertEqual(c.fit_bounds(n,code),(None,None))
    def test_fit_from_table_and_native(self):
        src=self.p/'table.csv';src.write_text(HEADER+'1;Ø25 H7;;;1;A\n2;Ø25;g6;;1;B\n3;Ø25;G6;;1;C\n',encoding='utf-8-sig')
        rows=c.prepared_rows(c.read_source(src),'m');self.assertEqual(rows[0]['maximum'],'25.021');self.assertEqual(rows[1]['minimum'],'24.98');self.assertIsNone(rows[2]['upper']);self.assertEqual(rows[0]['fit_code'],'H7')
        a=c.rows_from(audit(native(1,'25',.025,'h6','Diameter')));self.assertEqual(a[0]['minimum'],'24.987');self.assertEqual(a[0]['maximum'],'25')
        d=m.spc.parse_cap_text(m.cap_payload(rows[:2],'PTEST').decode('utf-16'));self.assertEqual(m.spc.verify_cap_document(d)[1:],(0,0))
    def test_persistence_revision_and_reset(self):
        edits={};r=self.rows[0];key=c.row_key(r);path=self.p/'edits.json'
        edits=c.update_edits(self.rows,edits,{'changes':[{'key':key,'edit':general(r)}]});c.write_edits(path,edits)
        self.assertEqual(c.prepared_rows(self.rows,'off',c.read_edits(path))[0]['upper'],'0.1')
        self.assertEqual(c.prepared_rows(self.rows,'f',c.read_edits(path))[0]['upper'],'0.1')
        self.assertIsNone(c.prepared_rows([dict(r,revision='new')],'off',c.read_edits(path))[0]['upper'])
        manual=dict(mode='manual',confirmed=True,nominal='3',type='linear',unit='mm',lower='-0.01',upper='0.02')
        self.assertEqual(c.prepared_rows(self.rows,'f',{key:manual})[0]['upper'],'0.02')
        self.assertIsNone(c.prepared_rows([dict(r,revision='new')],'f',{key:manual})[0]['upper'])
        self.assertRaises(ValueError,c.update_edits,self.rows,edits,{'changes':[{'key':'bad','edit':general(r)}]})
        self.assertEqual(c.update_edits(self.rows,edits,{'changes':[{'key':key,'edit':None}]}),{})
    def test_invalid_manual_and_general(self):
        r=self.rows[0];edit={'mode':'manual','confirmed':True,'nominal':'3','lower':'0','upper':'0','type':'linear','unit':'mm'}
        self.assertRaises(ValueError,c.edited_row,r,edit)
        self.assertRaises(ValueError,c.edited_row,r,dict(general(r),confirmed=False))
        self.assertRaises(ValueError,c.edited_row,r,dict(general(r),individual_tolerance_checked=False))
        self.assertRaises(ValueError,c.edited_row,dict(r,tolerance_raw='H7'),general(r))
        self.assertRaises(ValueError,c.edited_row,dict(r,other_raw='REF'),general(r))
    def test_isolated_preview_and_stale_changes(self):
        r=self.rows[0];path=self.p/'edits.json';c.write_edits(path,{c.row_key(r):general(r)})
        rows=c.prepared_rows(self.rows,'m',c.read_edits(path));req=self.p/'request.json';dest=self.p/'preview.txt'
        payload={'mode':'preview','indices':[0],'output':str(dest),'pn':'PTEST','review_confirmed':True,'iso_confirmed':True,'iso_class':'m','edits_path':str(path),'evidence_keys':[rows[0]['evidence_key']],'effective_keys':[rows[0]['effective_key']]}
        def run():
            req.write_text(json.dumps(payload));return subprocess.run([sys.executable,'-I',str(ROOT/'Export-DraftingSelection.py'),str(self.src),str(req)],capture_output=True)
        p=run();self.assertEqual(p.returncode,0,p.stderr);self.assertIn('2.9000 | 3.1000 | 3.0000',dest.read_text(encoding='utf-8-sig'));old=dest.read_bytes()
        c.write_edits(path,{c.row_key(r):dict(mode='manual',confirmed=True,nominal='3',type='linear',unit='mm',lower='-0.01',upper='0.02')});self.assertNotEqual(run().returncode,0);self.assertEqual(dest.read_bytes(),old)
    def test_edit_cli_rebuild(self):
        r=self.rows[0];path=self.p/'edits.json';req=self.p/'edit.json';req.write_text(json.dumps({'changes':[{'key':c.row_key(r),'edit':general(r)}]}))
        cmd=[sys.executable,'-I',str(ROOT/'Build-DraftingControl.py'),str(self.src),'--edits',str(path)]
        p=subprocess.run(cmd+['--edit-request',str(req)],capture_output=True);self.assertEqual(p.returncode,0,p.stderr)
        out=self.p/'report';p=subprocess.run(cmd+['--iso','m','--out',str(out)],capture_output=True);self.assertEqual(p.returncode,0,p.stderr)
        self.assertEqual(json.loads((out/'Controle-cotes.json').read_text())['rows'][0]['upper'],'0.1')
if __name__=='__main__':unittest.main(verbosity=2)
