"""11.3: geometric tolerances / surface finish from typed IAnnotations evidence, angle + GDT CAP."""
import csv, importlib.util, io, pathlib, sys, tempfile, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
spec=importlib.util.spec_from_file_location('selection_export_ann',ROOT/'Export-DraftingSelection.py')
mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
c=mod._control;spc=mod.spc

def read(v):return {'status':'read','value':v}
def frame(i,symbol,value_m,zone='Box',mod='None',other='None',unit='Length',datums=()):
    groups=[{'index':g,'count':read(len(m)),'members':[{'index':j,'data':read({'outText':[t],'outModifiers':[]})} for j,t in enumerate(m)]} for g,m in enumerate(datums)]
    return {'index':i,'fields':{'GetGeometricToleranceFrameToleranceSymbolType':read(symbol),'GetGeometricToleranceFrameToleranceZoneType':read(zone),
        'GetGeometricToleranceFrameToleranceValue':read({'si_value':value_m,'unit_type':unit,'unit_symbol':None,'fields':{}}),
        'GetGeometricToleranceFrameModifierType':read(mod),'GetGeometricToleranceFrameOtherModifierType':read(other),
        'GetGeometricToleranceFrameDatumFeatureSystemCount':read(len(groups))},'datum_groups':groups}
def gdt(eid,frames,native='TopSolid.Cad.Drafting.DB.Tolerancing.GeometricToleranceEntity'):
    return {'key':'REV|'+eid,'id':eid,'native_type':native,'view_ids':['5'],'geometric':{'count':read(len(frames)),'frames':frames,'truncated':False} if frames is not None else None}
def audit(gdts=(),surfaces=()):
    table=[['1','17,425','[0;+0,05]','','1','A']]
    return {'schema':'tsm-drafting-dimensions-audit/1','read_only':True,'status':'read-completed-review-required','documents':[{'name':'TEST','revision':'REV','page_count':1,'dirty_unchanged':True,'dirty_before':False,'dirty_after':False,
        'tables':[{'native_type':'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity','id':'12','rows':1,'columns':6,'cells':[{'row':0,'column':j,'status':'read','text':v} for j,v in enumerate(table[0])]}],
        'geometric_tolerances':list(gdts),'surface_finishes':list(surfaces)}]}

class Annotations(unittest.TestCase):
    def test_position_frame_to_cap(self):
        rows=c.rows_from(audit([gdt('40',[frame(0,'Position',0.00005,zone='Cylinder',datums=(['A'],['B']))])]))
        g=[r for r in rows if r['type']=='geometric'][0]
        self.assertEqual((g['nominal'],g['lower'],g['upper'],g['maximum'],g['status']),('0','0','0.05','0.05','limits-from-native-review'))
        self.assertIn('Localisation Ø0.05 | A | B',g['label'])
        doc=spc.parse_cap_text(mod.cap_payload(rows,'PTEST',experimental_confirmed=True).decode('utf-16'));self.assertEqual(spc.verify_cap_document(doc)[1:],(0,0))
        f=next(r.fields for r in doc.records if r.fields[20]=='0.0000');self.assertEqual((f[14],f[20],f[21],f[22]),('mm','0.0000','0.0500','0.0250'))
    def test_modifier_or_unknown_unit_blocks_cap(self):
        rows=c.rows_from(audit([gdt('41',[frame(0,'Position',0.0001,mod='MaximumMaterial')]),gdt('42',[frame(0,'Flatness',0.00002,unit='Angle')])]))
        g=[r for r in rows if r['type']=='geometric']
        self.assertEqual([r['status'] for r in g],['tolerance-unresolved','tolerance-unresolved'])
        with self.assertRaisesRegex(ValueError,'CAP bloqué'):mod.cap_payload(rows,'PTEST')
    def test_datum_symbol_and_multi_frame(self):
        rows=c.rows_from(audit([gdt('43',None,native='TopSolid.Cad.Drafting.DB.Tolerancing.DatumFeatureEntity'),gdt('44',[frame(0,'Flatness',0.00001),frame(1,'Parallelism',0.00002,datums=(['A'],))])]))
        g=[r for r in rows if r['type']=='geometric']
        self.assertEqual([r['marker'] for r in g],['44.1','44.2']);self.assertEqual(len({r['element_key'] for r in g}),2)
        self.assertEqual(g[1]['gdt_datums'],['A'])
        data=mod.csv_payload(g);rec=list(csv.DictReader(io.StringIO(data.decode('utf-8-sig')),delimiter=';'))
        self.assertEqual(rec[1]['Références GPS'],'A');self.assertEqual(rec[0]['Symbole GPS'],'Flatness')
    def test_unclassified_symbol_not_cap(self):
        g=[r for r in c.rows_from(audit([gdt('45',[frame(0,'Unclassified',0.00001)])])) if r['type']=='geometric'][0]
        self.assertEqual(g['status'],'tolerance-unresolved')
    def test_surface_finish_listed_not_cap(self):
        rows=c.rows_from(audit(surfaces=[{'key':'REV|50','id':'50','native_type':'X.SurfaceFinishEntity','view_ids':['5'],'text':read('Ra 1,6')}]))
        s=[r for r in rows if r['type']=='surface'][0]
        self.assertEqual((s['status'],s['label']),('surface-review','État de surface Ra 1,6'))
        with self.assertRaisesRegex(ValueError,'CAP bloqué'):mod.cap_payload(rows,'PTEST')
    def test_missing_modifier_and_datum_evidence(self):
        fr=frame(0,'Position',0.00005,datums=(['A'],))
        fr['fields']['GetGeometricToleranceFrameModifierType']={'status':'failed'}
        g=[r for r in c.rows_from(audit([gdt('55',[fr])])) if r['type']=='geometric'][0]
        self.assertEqual(g['status'],'tolerance-unresolved')
        fr=frame(0,'Position',0.00005,datums=(['A'],))
        fr['datum_groups'][0]['members'][0]['data']['value']['outModifiers']=['MaximumMaterial']
        g=[r for r in c.rows_from(audit([gdt('56',[fr])])) if r['type']=='geometric'][0]
        self.assertEqual(g['status'],'tolerance-unresolved')
    def test_experimental_gate(self):
        rows=c.rows_from(audit([gdt('57',[frame(0,'Flatness',0.00005)])]))
        with self.assertRaisesRegex(ValueError,'expérimental'):mod.cap_payload(rows,'PTEST')
        self.assertTrue(mod.cap_payload(rows,'PTEST',experimental_confirmed=True))
    def test_legacy_columns_kept(self):
        self.assertEqual(len(mod.LEGACY_COLUMNS),29);self.assertEqual(mod.LEGACY_COLUMNS[-1][0],'shorter_side_mm')

if __name__=='__main__':unittest.main(verbosity=2)
