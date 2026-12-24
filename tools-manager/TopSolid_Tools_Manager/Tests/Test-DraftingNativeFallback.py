import sys, pathlib, unittest, importlib.util
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
def _load(name,path):
    # SourceFileLoader.load_module() is deprecated and removed in recent Python; exec_module works on 3.10+.
    spec=importlib.util.spec_from_file_location(name,str(path));mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod);return mod
m=_load('native_export',pathlib.Path(__file__).resolve().parents[1]/'Export-DraftingSelection.py')
old=_load('old_tests',pathlib.Path(__file__).with_name('Test-DraftingSelectionExport.py'))
def element(i,display,kind='Linear',unit='mm',prefix='',suffix=''):
    return dict(id=str(i),key='rev|'+str(i),status='raw-read',native_type='TopSolid.Cad.Drafting.DB.Dimensions.'+kind+'DimensionEntity',view_ids=['2'],data=dict(outDisplayedText=display,outUnitSymbol=unit,outPrefix=prefix,outSuffix=suffix,outValue=0.017425))
def audit(*items):
    a=old.audit();d=a['documents'][0];d['tables']=[];d['dimensions']=list(items);return a
class Native(unittest.TestCase):
    def test_native_explicit(self):
        rows=m._control.rows_from(audit(element(1,'17,425 [0;+0,05]'),element(2,'Ø33,18 [+0,06;+0,10]','Diameter'),element(3,'10 ±0,1')))
        self.assertEqual(rows[0]['maximum'],'17.475');self.assertEqual(rows[1]['minimum'],'33.24');self.assertEqual(rows[2]['minimum'],'9.9')
        p=m.spc.parse_cap_text(m.cap_payload(rows,'PTEST').decode('utf-16'));self.assertEqual(len(p.records),3);self.assertEqual(m.spc.verify_cap_document(p)[1:],(0,0));self.assertIn('ID natif',m.csv_payload(rows).decode('utf-8-sig'))
    def test_unknown_not_guessed(self):
        for e in [element(1,'17,425'),element(1,'17,425 h7'),element(1,'<>'),element(1,'17,425 ±0,1',unit=''),element(1,'17,425 ±0,1',suffix='REF')]:
            rows=m._control.rows_from(audit(e));self.assertIsNone(rows[0]['minimum']);self.assertRaises(ValueError,m.cap_payload,rows,'PTEST')
    def test_supported_native_fit(self):
        r=m._control.rows_from(audit(element(1,'17,425 H7')))[0]
        self.assertEqual((r['lower'],r['upper'],r['fit_code']),('0','0.018','H7'))
    def test_angle_csv_only(self):
        rows=m._control.rows_from(audit(element(1,'45° ±0,1','Angular','°')));self.assertEqual(rows[0]['minimum'],'44.9');self.assertRaises(ValueError,m.cap_payload,rows,'PTEST')
    def test_no_duplicates_table_first(self):
        a=old.audit();a['documents'][0]['dimensions']=[element(1,'10 ±0,1')];self.assertEqual(len(m._control.rows_from(a)),5)
    def test_empty_and_duplicate(self):
        self.assertRaisesRegex(ValueError,'Aucune cote',m._control.rows_from,audit());self.assertRaises(ValueError,m._control.rows_from,audit(element(1,'10'),element(1,'11')))
    def test_dirty_guard(self):
        a=audit(element(1,'10'));a['documents'][0]['dirty_unchanged']=False;self.assertRaises(ValueError,m._control.rows_from,a)
if __name__=='__main__':unittest.main(verbosity=2)
