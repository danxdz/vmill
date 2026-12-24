import sys,unittest,tempfile,pathlib
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
import SPC_Standalone as a
c=a.control
# Reuse existing typed native fixtures, not a customer's drawing.
import importlib.util
spec=importlib.util.spec_from_file_location('ann_fixture',pathlib.Path(__file__).with_name('Test-DraftingAnnotations.py'));f=importlib.util.module_from_spec(spec);spec.loader.exec_module(f)

def make_audit(native):
    a=f.audit(native);d=a['documents'][0];rows=[['1','[Symétrie | 0,1 | B]','','','1','H3'],['2','[Symétrie | 0,1 | B]','','','1','G4'],['3','B','','','1','A1'],['4','25','','','1','F4'],['5','Détrompeur','','','1','E1'],['6','30','±0,02','','1','A1']]
    d['tables'][0].update(rows=len(rows),cells=[{'row':i,'column':j,'status':'read','text':v} for i,r in enumerate(rows) for j,v in enumerate(r)])
    d['dimensions']=[{'id':'100','key':'REV|100','status':'raw-read','native_type':'TopSolid.Cad.Drafting.DB.Detailing.Tolerancing.Dimensions.LinearBasicDimensionEntity','annotation_type':'LinearDimension','data':{'outDisplayedText':'25','outValue':.025,'outUnitSymbol':'mm','outUnitType':'Length'}}]
    return a

def frames():return [f.gdt(str(i),[f.frame(0,'Symmetry',.0001,zone='None',datums=(['B'],))]) for i in (40,41)]
class CompleteInspection(unittest.TestCase):
    def test_native_table_keeps_markers_without_duplicates(self):
        rows=c.prepared_rows(c.rows_from(make_audit(frames())),'m');self.assertEqual(len(rows),6)
        self.assertEqual([r['marker'] for r in rows],[1,2,3,4,5,6]);self.assertEqual(rows[3]['status'],'possible-basic-reference');self.assertEqual(rows[2]['type'],'datum');self.assertEqual(rows[4]['type'],'qualitative')
        self.assertEqual(sum(a.eligible(r) for r in rows),1);self.assertEqual(sum(a.eligible(r,True) for r in rows),3)
        self.assertTrue(all(r['element_key'] is None for r in rows[:2]));self.assertEqual(rows[0]['maximum'],'0.1')
        doc=a.export.spc.parse_cap_text(a.export.cap_payload([r for r in rows if a.eligible(r,True)],'TEST',True,True).decode('utf-16'));self.assertEqual(a.export.spc.verify_cap_document(doc)[1:],(0,0));self.assertEqual(len(doc.records),3)
    def test_attribute_export_requires_confirmation(self):
        rows=c.prepared_rows(c.rows_from(make_audit(frames())),'m');v=rows[4]
        self.assertTrue(a.export.attribute_eligible(v));self.assertFalse(a.export.attribute_eligible(rows[2]))
        with self.assertRaisesRegex(ValueError,'confirmation'):a.export.cap_payload([v],'TEST')
        doc=a.export.spc.parse_cap_text(a.export.cap_payload([r for r in rows if a.eligible(r,True,True)],'TEST',True,True,True).decode('utf-16'))
        self.assertEqual(len(doc.records),4);self.assertEqual(sum(r.fields[a.export.spc.IDX_TYPE]=='A' for r in doc.records),1);self.assertEqual(a.export.spc.verify_cap_document(doc)[1:],(0,0))
    def test_missing_frame_does_not_duplicate_cap(self):
        rows=c.rows_from(make_audit(frames()[:1]));self.assertFalse(any(a.eligible(r,True) for r in rows if r['type']=='geometric'))
    def test_csv_gps_and_basic_are_review_only(self):
        with tempfile.TemporaryDirectory() as d:
            p=pathlib.Path(d)/'t.csv';p.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;[Symétrie | 0,1 | B];;;1;G4\n2;25;;;1;F4\n',encoding='utf-8-sig');rows=c.prepared_rows(c.read_source(p),'m');self.assertEqual([r['status'] for r in rows],['gps-table-review','possible-basic-reference'])
    def test_unknown_gps_modifier_not_parsed(self):
        self.assertIsNone(c.parse_table_gps('[Symétrie | 0,1 M | B]'))
    def test_native_basic_no_iso(self):
        d=make_audit(frames())['documents'][0];r=c.prepared_rows(c.native_rows(d),'m')[0];self.assertEqual(r['status'],'basic-reference');self.assertFalse(a.eligible(r,True))
if __name__=='__main__':unittest.main(verbosity=2)
